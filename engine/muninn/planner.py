"""Decide, without touching anything, where every file of a source would go.

A plan is a list of items (copy this file there, skip that one and why) plus the
questions that still need an answer before it can run. Building a plan reads the
source, the ledger and the names of folders on the working drive. It writes
nothing, which is what makes a dry run safe.
"""

from __future__ import annotations

import os
import re
from collections import Counter
from dataclasses import dataclass, field
from datetime import date
from pathlib import Path, PurePosixPath
from typing import Any, Callable

from .cards import RAW_EXTS, group_key, is_recorded, lead_order
from .config import (ACRONYM, Settings, date_values, fill_folder_part, folder_name, format_date_pattern,
                     month_folder_parts, split_rel, tidy_text)
from .errors import ConfigError
from .hashing import hash_file, quick_fingerprint
from .ledger import PRESENT_STATES, WORKING_ROLES, Ledger
from .metadata import clock_unset, merge_marks, mtime_capture
from .model import KIND_AUX, KIND_PHOTO, KIND_SIDECAR, KIND_VIDEO, Meta, Source, SourceFile
from .picks import pick_reasons
from .platform import PlatformAdapter, Volume

MODE_CLEAN = "clean_import"
MODE_BACKUP = "field_backup"

_DATED = re.compile(r"^\d{8}[-_]")
_GENERIC_LABELS = {"", "untitled", "no name", "noname", "sd card", "disk", "volume"}
_BAD_CHARS = re.compile(r'[\\/:*?"<>|\x00-\x1f]')


@dataclass
class PlanOptions:
    mode: str = MODE_CLEAN
    already_culled: bool | None = None      # None = not answered yet
    include_old: bool | None = None         # None = follow the settings
    bring_back: list[str] = field(default_factory=list)          # rels to import although cleared
    leave_out: list[str] = field(default_factory=list)           # rels the person unticked
    recopy_all: bool = False                # field backup: copy the whole card again
    skip_learning: bool = False             # go on without reading the working drive first
    to: str = "working"                     # field backup: "backup" = onto the backup drive
    # "No, skip them" on the older photos: when the run starts, the older photos this
    # plan leaves out are recorded as not kept, so the card is not asked about them again.
    remember_skip: bool = False
    # Where a clean import goes: None = not answered (asked when "Ask where to import" is
    # on, else the inboxes), "" = the inboxes, or a folder of the working drive (a
    # project), as a path inside the drive.
    into: str | None = None
    # The job a clean import is for (decision 60): {"client": its name in the settings,
    # "name": what the job is called, "date": the day it is filed under}. None = not
    # answered (asked when import.ask_job is on).
    job: dict | None = None
    # The copy on the backup drive (decision 49): "card" = the card as it is, in a folder
    # of Card Backups; "import" = the files the import brought in, in the same folders
    # and under the same names as on the working drive. "" = as the settings say
    # (import.backup_layout); the engine fills it in when it plans.
    layout: str = ""

    @classmethod
    def from_json(cls, data: dict | None) -> "PlanOptions":
        data = dict(data or {})
        known = {k: data[k] for k in cls.__dataclass_fields__ if k in data}
        return cls(**known)

    def to_json(self) -> dict:
        return {k: getattr(self, k) for k in self.__dataclass_fields__}


@dataclass
class PlanItem:
    rel: str
    kind: str
    size: int
    status: str          # new | changed | old | imported | seen_not_kept | lost_track | backed_up
    action: str          # copy | adopt | skip | blocked
    reason: str = ""
    dest_rel: str = ""
    role: str = "working"
    capture: str = ""
    camera: str = ""
    is_pick: bool = False
    pick_reasons: list[str] = field(default_factory=list)
    warnings: list[str] = field(default_factory=list)
    file: SourceFile | None = None

    def to_json(self) -> dict:
        return {
            "rel": self.rel, "kind": self.kind, "size": self.size, "status": self.status,
            "action": self.action, "reason": self.reason, "dest": self.dest_rel,
            "capture": self.capture, "camera": self.camera, "is_pick": self.is_pick,
            "pick_reasons": self.pick_reasons, "warnings": self.warnings,
        }


@dataclass
class Plan:
    mode: str
    source: Source
    options: PlanOptions
    dest_root: Path
    dest_volume: Volume | None
    items: list[PlanItem] = field(default_factory=list)
    needs: list[dict] = field(default_factory=list)
    summary: dict = field(default_factory=dict)

    @property
    def ready(self) -> bool:
        return not self.needs and not any(i.action == "blocked" for i in self.items)

    def to_json(self, with_items: bool = True) -> dict:
        out = {
            "mode": self.mode, "source": self.source.to_json(), "ready": self.ready,
            "dest_root": str(self.dest_root),
            "dest_volume": self.dest_volume.to_json() if self.dest_volume else None,
            "needs": self.needs, "summary": self.summary,
            "options": self.options.to_json(),
        }
        if with_items:
            out["items"] = [i.to_json() for i in self.items]
        return out


# ---- helpers ---------------------------------------------------------------------

def safe_component(text: str) -> str:
    """A folder or file name that every file system accepts."""
    cleaned = _BAD_CHARS.sub(" ", text).strip().strip(".")
    return re.sub(r"\s+", " ", cleaned)


def card_label(source: Source, files: list[SourceFile]) -> str:
    """A name for the card: its own, or "Sony card" when it only says "Untitled"."""
    if source.label.strip().lower() not in _GENERIC_LABELS:
        return safe_component(source.label)
    makes = Counter(f.meta.make.split()[0].title() for f in files if f.is_primary and f.meta.make)
    if makes:
        return f"{makes.most_common(1)[0][0]} card"
    return "Card"


def capture_of(f: SourceFile) -> tuple[str, bool]:
    """(capture time, came_from_file_time)."""
    if f.meta.capture:
        return f.meta.capture, False
    return mtime_capture(f.mtime_ns), True


def member_suffix(member: SourceFile, lead_stem: str) -> str:
    """What follows the shared base name: ".ARW", ".xmp", "M01.XML"."""
    if member.name.lower().startswith(lead_stem.lower()):
        return member.name[len(lead_stem):]
    return "." + member.ext if member.ext else ""


class _Namer:
    """Hands out final names. Nothing existing is ever reused for a different file."""

    def __init__(self, dest_root: Path, adapter: PlatformAdapter, full_check=None):
        self.dest_root = dest_root
        self.adapter = adapter
        self.full_check = full_check
        self.taken: set[str] = set()

    def state(self, dest_rel: str, src: SourceFile) -> str:
        """free | same (the very same file is already there) | different."""
        if dest_rel.lower() in self.taken:
            return "different"
        target = self.dest_root.joinpath(*PurePosixPath(dest_rel).parts)
        if not os.path.lexists(target):
            return "free"
        try:
            if os.stat(target).st_size == src.size and \
                    quick_fingerprint(target, src.size, self.adapter.open_read) == src.quick_fp:
                # A look-alike. The run still reads both files in full before it takes
                # the existing one as the copy; with the full check that happens now.
                if self.full_check is None or \
                        hash_file(target, opener=self.adapter.open_read)[0] == self.full_check(src):
                    return "same"
        except OSError:
            pass
        return "different"

    def claim(self, dest_rel: str) -> None:
        self.taken.add(dest_rel.lower())


# ---- the plan --------------------------------------------------------------------

def file_status(f: SourceFile, ledger: Ledger, full_check=None) -> str:
    """How the ledger knows this exact content. Content decides, never the name.

    ``full_check`` (optional) reads the whole file and returns its checksum, for
    people who want more than the content samples before a file is skipped.
    """
    if not f.quick_fp:
        return "unreadable"
    row = ledger.find_file(f.quick_fp, f.size)
    if row is None:
        return "changed" if ledger.find_same_shot(f) else "new"
    if full_check is not None and row["full_hash"] and full_check(f) != row["full_hash"]:
        return "changed"
    f.file_id = int(row["id"])
    status = ledger.status_of(f.file_id)
    return {"imported": "imported", "cleared": "seen_not_kept", "left_out": "seen_not_kept",
            "lost_track": "lost_track", "backed_up": "backed_up"}.get(status, "new")


def build_plan(source: Source, files: list[SourceFile], settings: Settings, ledger: Ledger,
               adapter: PlatformAdapter, dest_root: Path, dest_volume: Volume | None,
               options: PlanOptions, today: date, into: dict | None = None,
               place_of: Callable[[Any], str] | None = None, job: dict | None = None) -> Plan:
    """``into``: a clean import into a project, with the folders that get its photos and
    its clips, as parts of paths inside the drive: {"photos": (...), "videos": (...)}.
    ``job``: a clean import for a job, as ``check_job`` gives it.
    ``place_of``: for the copy on the backup drive with the import's folders, where the
    import put a file (from its ledger row), inside the working drive, or ""."""
    plan = Plan(mode=options.mode, source=source, options=options, dest_root=Path(dest_root),
                dest_volume=dest_volume)
    if options.mode == MODE_BACKUP and options.layout == "import" and place_of is not None:
        _plan_import_copy(plan, files, ledger, adapter, place_of)
    elif options.mode == MODE_BACKUP:
        _plan_field_backup(plan, files, settings, ledger, today)
    else:
        _plan_clean_import(plan, files, settings, ledger, adapter, today, into, job)
    _check_never_into_source(plan)
    _check_space(plan, adapter)
    return plan


def _plan_field_backup(plan: Plan, files: list[SourceFile], settings: Settings, ledger: Ledger,
                       today: date) -> None:
    base = settings.folder("card_backups")
    label = card_label(plan.source, files)
    name = safe_component(format_date_pattern(
        settings["folders"]["card_backup_folder"], today.year, today.month, today.day,
        card_name=label)) or label
    folder, n = name, 2
    while os.path.lexists(plan.dest_root.joinpath(*base, folder)):
        folder = f"{name} ({n})"
        n += 1
    prefix = "/".join((*base, folder))
    counts: Counter = Counter()
    volume_key = plan.dest_volume.key if plan.dest_volume else ""
    for f in files:
        status, action, reason = "new", "copy", ""
        row = ledger.find_file(f.quick_fp, f.size) if f.quick_fp else None
        if not f.quick_fp:
            status, action, reason = "unreadable", "skip", "could not be read from the card"
        if row is not None:
            f.file_id = int(row["id"])
            if not plan.options.recopy_all and _has_live_backup(ledger, f.file_id, volume_key,
                                                                plan.dest_root):
                status, action, reason = "backed_up", "skip", "already in a field backup"
        capture, _ = capture_of(f)
        item = PlanItem(rel=f.rel, kind=f.kind, size=f.size, status=status, action=action,
                        reason=reason, dest_rel=f"{prefix}/{f.rel}" if action == "copy" else "",
                        role="field_backup", capture=capture if f.is_primary else "",
                        camera=f.meta.model, file=f)
        plan.items.append(item)
        counts[(f.kind, action)] += 1
    to_copy = [i for i in plan.items if i.action == "copy"]
    plan.summary = {
        "label": label, "folder": prefix,
        "files_to_copy": len(to_copy), "bytes_to_copy": sum(i.size for i in to_copy),
        "photos": counts[(KIND_PHOTO, "copy")], "videos": counts[(KIND_VIDEO, "copy")],
        "already_backed_up": sum(1 for i in plan.items if i.action == "skip"),
        "files_on_card": len(plan.items),
    }


def _plan_import_copy(plan: Plan, files: list[SourceFile], ledger: Ledger,
                      adapter: PlatformAdapter, place_of: Callable[[Any], str]) -> None:
    """The copy on the backup drive with the import's folders (decision 49). Each file of
    the card that the import brought in is copied from the card to the place the import
    gave it, inside the backup drive: same folders, same name. A file the import did not
    take is not copied. A look-alike already there (put there by a sync tool) is read in
    full and taken as the copy when it is the same; nothing there is ever replaced."""
    volume_key = plan.dest_volume.key if plan.dest_volume else ""
    namer = _Namer(plan.dest_root, adapter)
    counts: Counter = Counter()
    planned: set[int] = set()
    for f in files:
        status, action, reason, dest, place = "imported", "skip", "", "", ""
        row = ledger.find_file(f.quick_fp, f.size) if f.quick_fp else None
        if not f.quick_fp:
            status, reason = "unreadable", "could not be read from the card"
        elif row is None:
            status, reason = "new", "not brought onto the working drive"
        else:
            f.file_id = int(row["id"])
            if row["decision"] in ("cleared", "left_out"):
                status, reason = "seen_not_kept", "not kept"
            elif f.file_id in planned or (not plan.options.recopy_all and _has_live_backup(
                    ledger, f.file_id, volume_key, plan.dest_root)):
                status, reason = "backed_up", "already on the backup drive"
            elif not (place := place_of(row)):
                status, reason = "new", "not brought onto the working drive"
            else:
                dest, n = place, 1
                path = PurePosixPath(place)
                while True:
                    state = namer.state(dest, f)
                    if state != "different" or n > 999:
                        break
                    n += 1
                    dest = str(path.with_name(f"{path.stem}-{n}{path.suffix}"))
                namer.claim(dest)
                planned.add(f.file_id)
                action = "adopt" if state == "same" else "copy"
                reason = "the same file is already there" if action == "adopt" else ""
        capture, _ = capture_of(f)
        item = PlanItem(rel=f.rel, kind=f.kind, size=f.size, status=status, action=action,
                        reason=reason, dest_rel=dest, role="field_backup",
                        capture=capture if f.is_primary else "", camera=f.meta.model, file=f)
        if dest != place:
            item.warnings.append("another file already has that name on the backup drive")
        plan.items.append(item)
        counts[(f.kind, action)] += 1
    going = [i for i in plan.items if i.action in ("copy", "adopt")]
    plan.summary = {
        "label": card_label(plan.source, files), "folder": "", "layout": "import",
        "files_to_copy": len(going), "bytes_to_copy": sum(i.size for i in going),
        "photos": counts[(KIND_PHOTO, "copy")] + counts[(KIND_PHOTO, "adopt")],
        "videos": counts[(KIND_VIDEO, "copy")] + counts[(KIND_VIDEO, "adopt")],
        "already_backed_up": sum(1 for i in plan.items if i.status == "backed_up"),
        "not_imported": sum(1 for i in plan.items
                            if i.action == "skip" and i.status in ("new", "seen_not_kept")),
        "files_on_card": len(plan.items),
    }


def _has_live_backup(ledger: Ledger, file_id: int, volume_key: str, dest_root: Path) -> bool:
    for c in ledger.copies_of(file_id):
        if c["role"] == "field_backup" and c["state"] == "verified" and c["volume_key"] == volume_key:
            if os.path.lexists(dest_root.joinpath(*PurePosixPath(c["rel"]).parts)):
                return True
    return False


def _working_copy_seen(ledger: Ledger, file_id: int | None, volume_key: str,
                       dest_root: Path) -> bool:
    """False only when the working drive is here and none of the file's copies is on it."""
    if file_id is None:
        return False
    looked = False
    for c in ledger.copies_of(file_id):
        if c["role"] not in WORKING_ROLES or c["state"] not in PRESENT_STATES:
            continue
        if c["volume_key"] != volume_key:
            return True            # on a drive that is not the one in front of us: cannot look
        looked = True
        try:
            if os.stat(dest_root.joinpath(*PurePosixPath(c["rel"]).parts)).st_size == int(c["size"]):
                return True
        except OSError:
            pass
    return not looked


def _plan_clean_import(plan: Plan, files: list[SourceFile], settings: Settings, ledger: Ledger,
                       adapter: PlatformAdapter, today: date, into: dict | None = None,
                       job: dict | None = None) -> None:
    options = plan.options
    by_rel = {f.rel: f for f in files}
    include_old = options.include_old
    if include_old is None:
        include_old = settings["import"]["old_photos"] == "include"
    bring_back = set(options.bring_back)
    leave_out = set(options.leave_out)

    # Group the files of one shot: RAW + JPEG + sidecars share a name and a fate.
    groups: dict[tuple, list[SourceFile]] = {}
    sidecars: dict[str, list[SourceFile]] = {}
    for f in files:
        if f.is_primary:
            groups.setdefault(group_key(f), []).append(f)
        elif f.kind == KIND_SIDECAR and f.parent_rel in by_rel:
            sidecars.setdefault(f.parent_rel, []).append(f)

    full_check = None
    if settings["import"].get("confirm_known") == "full":
        def full_check(f: SourceFile) -> str:
            return hash_file(f.path, opener=adapter.open_read)[0]

    volume_key = plan.dest_volume.key if plan.dest_volume else ""
    namer = _Namer(plan.dest_root, adapter, full_check)
    inbox = settings.folder("inbox")
    counts: Counter = Counter()
    pick_groups = 0
    drafts: list[tuple[list[SourceFile], list[SourceFile], dict[str, PlanItem], Meta]] = []

    # How the ledger knows each file, and for each camera body the newest photo of THIS
    # card that was already handled (imported, or decided on). Only a file of the card
    # itself moves that mark: an export or a photo from another card on the working
    # drive says nothing about which photos of this card were passed over.
    statuses: dict[str, str] = {}
    handled_until: dict[str, str] = {}
    for members in groups.values():
        for m in members:
            status = file_status(m, ledger, full_check)
            if status == "imported" and not _working_copy_seen(ledger, m.file_id, volume_key,
                                                                plan.dest_root):
                status = "lost_track"       # the ledger says imported, the drive says otherwise
            statuses[m.rel] = status
            if status in _HANDLED and m.meta.capture and m.meta.camera_key:
                ck = m.meta.camera_key
                if m.meta.capture > handled_until.get(ck, ""):
                    handled_until[ck] = m.meta.capture

    for key in sorted(groups):
        members = sorted(groups[key], key=lead_order)
        lead = members[0]
        marks = Meta()
        for m in members:
            merge_marks(marks, m.meta)
        reasons = pick_reasons(marks, settings) if lead.kind == KIND_PHOTO else []
        items: dict[str, PlanItem] = {}
        for m in members:
            status = statuses[m.rel]
            capture, from_file_time = capture_of(m)
            # "Old" is only for a file the ledger has never met: one that a run tried and
            # failed to copy stays "new" and is offered again.
            if status == "new" and m.file_id is None and m.meta.capture and m.meta.camera_key:
                if m.meta.capture < handled_until.get(m.meta.camera_key, ""):
                    status = "old"
            action, reason = _decide(status, m.rel, include_old, bring_back, leave_out)
            item = PlanItem(rel=m.rel, kind=m.kind, size=m.size, status=status, action=action,
                            reason=reason, capture=capture, camera=m.meta.model,
                            is_pick=bool(reasons), pick_reasons=list(reasons), file=m)
            if from_file_time:
                item.warnings.append("no date in the file: the file's own time is used")
            items[m.rel] = item
        if reasons and any(i.action == "copy" for i in items.values()):
            pick_groups += 1
        drafts.append((members, [s for m in members for s in sidecars.get(m.rel, [])], items,
                       marks))

    # Where the photos wait to be culled: the main inbox, or the Photos Inbox inside the
    # project an import goes into, with the same To Cull and To Import folders (decision
    # 57). None: into a project's photo folder (decision 46), where marks change nothing,
    # so whether the card was culled is not asked.
    # None too for a job (decision 60): its photos go into the folder of their day.
    photo_inbox = None if job else (into.get("inbox") or None) if into else inbox
    ask_culled = (settings["import"]["ask_already_culled"] and options.already_culled is None
                  and pick_groups > 0 and photo_inbox is not None)
    culled = bool(options.already_culled)

    for members, side, items, marks in drafts:
        lead = members[0]
        to_copy = [m for m in members if items[m.rel].action == "copy"]
        if to_copy:
            ymd = _ymd(lead)
            if job and clock_unset(capture_of(lead)[0]):
                # The camera's clock was never set: the day of the job is the best known.
                ymd = tuple(int(n) for n in job["date"].split("-"))
                for m in to_copy:
                    items[m.rel].warnings.append("the camera's clock was not set: "
                                                 "filed under the date of the job")
            is_pick = items[lead.rel].is_pick
            if job:
                folder = job_day_folder(settings, job, lead.kind, ymd)
                if lead.kind == KIND_VIDEO:
                    folder = (*folder, *_camera_folder(settings, lead))
            elif lead.kind == KIND_PHOTO and photo_inbox is not None:
                if culled and is_pick and settings["import"]["picks_by_month"]:
                    folder = (*photo_inbox, *settings.folder("to_import"),
                              _month_name(settings, ymd, today))
                elif culled and is_pick:
                    folder = (*photo_inbox, *settings.folder("to_import"))
                else:
                    folder = (*photo_inbox, *settings.folder("to_cull"))
            elif into:
                folder = into["photos"] if lead.kind == KIND_PHOTO else into["videos"]
            else:
                folder = _video_folder(settings, ymd, lead)
            _name_group(lead, to_copy, side, items, folder, ymd, settings, namer, ledger)
        for s in side:
            if s.rel not in items and is_recorded(s) and items[s.parent_rel].status == "imported":
                late = _late_recorded(s, by_rel[s.parent_rel], ledger, volume_key, plan.dest_root,
                                      namer)
                if late:
                    items[s.rel] = late
        for m in members:
            plan.items.append(items[m.rel])
            for s in side:
                if s.parent_rel == m.rel and s.rel in items:
                    plan.items.append(items[s.rel])
            counts[(m.kind, items[m.rel].status, items[m.rel].action)] += 1

    plan.needs = []
    if ask_culled:
        plan.needs.insert(0, {"type": "already_culled", "picks": pick_groups})
    old_ones = [i for i in plan.items if i.status == "old" and i.kind in (KIND_PHOTO, KIND_VIDEO)]
    if old_ones and options.include_old is None and settings["import"]["old_photos"] == "ask":
        days = sorted(i.capture[:10] for i in old_ones if i.capture)
        plan.needs.insert(0, {"type": "old_photos", "count": len(old_ones),
                              "from": days[0] if days else "", "to": days[-1] if days else "",
                              "days": _old_days(plan.items),
                              "known_on_drive": ledger.count_on_drive(volume_key)})
    plan.summary = _summary(plan, pick_groups, sum(1 for f in files if f.kind == KIND_AUX),
                            photo_inbox or inbox, settings, sidecars)
    plan.summary["unrecognised"] = sum(1 for f in files if f.unrecognised)


# A card file in one of these states shows the card was dealt with up to its moment.
_HANDLED = {"imported", "seen_not_kept", "lost_track"}


def _old_days(items: list[PlanItem]) -> list[dict]:
    """The shooting days that hold older photos, each with what became of that day's files.

    One line per day and camera: how many are on the card, how many are already on the
    working drive, how many are the older ones in question. It lets the person see at a
    glance that these are the photos left behind on days already brought in. Each line
    also names those files, by their place on the card, in the order they were taken:
    ``older_files`` and ``already_files``.
    """
    table: dict[tuple[str, str], dict] = {}
    for i in sorted(items, key=lambda i: (i.capture, i.rel)):
        if i.kind not in (KIND_PHOTO, KIND_VIDEO) or not i.capture:
            continue
        row = table.setdefault((i.capture[:10], i.camera), {
            "day": i.capture[:10], "camera": i.camera, "on_card": 0, "already": 0, "older": 0,
            "older_files": [], "already_files": []})
        row["on_card"] += 1
        if i.status == "imported":
            row["already"] += 1
            row["already_files"].append(i.rel)
        elif i.status == "old":
            row["older"] += 1
            row["older_files"].append(i.rel)
    return [table[k] for k in sorted(table) if table[k]["older"]]


def _decide(status: str, rel: str, include_old: bool, bring_back: set[str],
            leave_out: set[str]) -> tuple[str, str]:
    if status == "unreadable":
        return "skip", "could not be read from the card"
    if rel in leave_out:
        return "skip", "left out by you"
    if status in ("new", "changed", "backed_up"):
        if status == "changed":
            return "copy", "a photo you imported before, changed on the card since"
        return "copy", ""
    if status == "old":
        if include_old or rel in bring_back:
            return "copy", "older photo, included"
        return "skip", "taken before photos of this card you already have, never imported"
    if status == "imported":
        return "skip", "already imported"
    if status == "seen_not_kept":
        if rel in bring_back:
            return "copy", "brought back"
        return "skip", "seen before, not kept"
    if status == "lost_track":
        if rel in bring_back:
            return "copy", "imported again"
        return "skip", "imported before, but its copy is not where Muninn left it"
    return "copy", ""


def _ymd(f: SourceFile) -> tuple[int, int, int]:
    capture, _ = capture_of(f)
    return int(capture[0:4]), int(capture[5:7]), int(capture[8:10])


def typed_words(project: str = "", words: dict | None = None) -> dict:
    """The words a person types for a project folder, made safe as parts of a name:
    the project, and the words of the settings. A word left empty stays empty."""
    out = {str(k).strip().lower(): safe_component(str(v or "").strip()) if str(v or "").strip()
           else "" for k, v in (words or {}).items()}
    out["project"] = safe_component(project.strip()) if project.strip() else ""
    return out


def _inside_project(name: str, project_folder: str, year: int, month: int, day: int,
                    typed: dict) -> str:
    """One folder inside a project folder, from its name in the settings: its path
    inside the drive, or "" when the name gives no folder.

    The name takes the words of the project folder's own name: the date, the project
    and the words of the settings. A word left empty is dropped with what joined it.
    """
    parts = []
    try:
        for raw in split_rel(name):
            text = safe_component(fill_folder_part(raw, date_values(year, month, day), typed))
            if text:
                parts.append(text)
    except (ConfigError, ValueError):
        return ""               # a name the settings check refuses makes no folder
    return str(PurePosixPath(project_folder, *parts)) if parts else ""


def project_subfolders(settings: Settings, project_folder: str, year: int, month: int,
                       day: int = 0, project: str = "", extra: bool = True,
                       words: dict | None = None) -> list[str]:
    """The folders a new project folder is given, empty: paths inside the drive. One
    for the photos that are kept, one for the clips that were organized, then those
    the settings add (``folders.project_extra``), each once. ``extra=False``: the two.
    """
    typed = typed_words(project, words)
    names = [str(settings["folders"][key]) for key in ("lightroom", "project_videos")]
    if extra:
        names += settings.extra_folders()
    out: list[str] = []
    for name in names:
        rel = _inside_project(name, project_folder, year, month, day, typed)
        if rel and rel not in out:
            out.append(rel)
    return out


def project_extra_folders(settings: Settings, project_folder: str, year: int, month: int,
                          day: int = 0, project: str = "", words: dict | None = None) -> list[str]:
    """What each line of ``folders.project_extra`` becomes, line for line: its path
    inside the drive, or "" for a line that gives no folder. For a settings screen."""
    typed = typed_words(project, words)
    return [_inside_project(name, project_folder, year, month, day, typed)
            for name in settings.extra_folders()]


def _month_name(settings: Settings, ymd: tuple[int, int, int], today: date) -> str:
    """The name of a month with no project in it, for the picks filed by month."""
    year, month = ymd[0], ymd[1]
    if settings["folders"]["month_from"] == "today":
        year, month = today.year, today.month
    # A project folder that lies inside another gives its own name, not the path.
    return safe_component(month_folder_parts(settings["folders"]["month_folder"], year, month)[-1])


def _day_folder(settings: Settings, ymd: tuple[int, int, int]) -> str:
    return safe_component(format_date_pattern(settings["folders"]["day_folder"], *ymd))


def _video_folder(settings: Settings, ymd: tuple[int, int, int],
                  lead: SourceFile) -> tuple[str, ...]:
    """Where a clip arrives: the Videos Inbox, what waits to be organized, its day, and
    its camera when the settings keep cameras apart. No project is asked for."""
    folder = (*settings.folder("videos_inbox"), *settings.folder("to_organize"),
              _day_folder(settings, ymd))
    return (*folder, *_camera_folder(settings, lead))


def _camera_folder(settings: Settings, lead: SourceFile) -> tuple[str, ...]:
    """The folder of the clip's camera, or none when cameras are not kept apart."""
    cams = settings["video_cameras"]
    mode = cams["mode"]
    make = lead.meta.make.strip()
    is_action = any(make.lower().startswith(a.lower()) for a in cams["action_makes"] if a) \
        if make else False
    if mode == "per_camera" or (mode == "action_apart" and is_action):
        name = cams["subfolders"].get(lead.meta.model, "")
        if not name:
            if is_action:
                name = next(a for a in cams["action_makes"] if make.lower().startswith(a.lower()))
            else:
                name = lead.meta.model or make or str(cams.get("unknown") or "Unknown camera")
        return (safe_component(name),)
    return ()


# ---- a job (decision 60) -------------------------------------------------------------

def check_job(settings: Settings, job: dict) -> dict:
    """A job as it was answered, checked: its client is one of the settings, its name can
    be a folder, its date is a day. With ``folder``, its place inside the drive."""
    wanted = tidy_text(job.get("client")).casefold()
    client = next((c for c in settings.clients() if c["name"] and c["name"].casefold() == wanted),
                  None)
    if client is None and tidy_text(job.get("acronym")):
        # A client of one job only: it comes with its acronym and is not in the settings.
        client = {"name": folder_name(job.get("client")),
                  "acronym": tidy_text(job.get("acronym")).upper()}
        if not client["name"]:
            raise ConfigError("The client has no name", ui_reason="job_client")
        if not ACRONYM.match(client["acronym"]):
            raise ConfigError("An acronym is 2 to 8 letters or digits", ui_reason="job_acronym")
        if any(c["acronym"] == client["acronym"] for c in settings.clients()):
            raise ConfigError(f"The acronym {client['acronym']} belongs to another client",
                              ui_reason="job_acronym_taken")
    if client is None:
        raise ConfigError(f"There is no client called {job.get('client')!r}", ui_reason="job_client")
    name = folder_name(job.get("name"))
    if not name:
        raise ConfigError("The job has no name", ui_reason="job_name")
    try:
        day = date.fromisoformat(str(job.get("date") or ""))
    except ValueError as exc:
        raise ConfigError(f"A day is written like 2026-12-24, not {job.get('date')!r}",
                          ui_reason="job_date") from exc
    out = {"client": client["name"], "acronym": client["acronym"], "name": name,
           "date": day.isoformat()}
    out["folder"] = "/".join(_job_parts(settings, "job_folder", out, (day.year, day.month, day.day)))
    return out


def _job_parts(settings: Settings, key: str, job: dict, ymd: tuple[int, int, int]) -> tuple[str, ...]:
    folders = settings["folders"]
    words = {"client": folder_name(job["client"]), "acronym": job["acronym"], "job": job["name"],
             "month_name": folder_name(folders["month_names"][ymd[1] - 1])}
    return tuple(folder_name(format_date_pattern(raw, *ymd, **words))
                 for raw in split_rel(str(folders[key])))


def job_day_folder(settings: Settings, job: dict, kind: str,
                   ymd: tuple[int, int, int]) -> tuple[str, ...]:
    """Where the photos or the videos of one day of a job go, inside the drive. The day is
    the one the file was captured, the job's own folder is the one of the job's date: a
    job that goes past midnight, or past the end of the year, stays in one place."""
    return (*job["folder"].split("/"),
            *_job_parts(settings, "job_photos" if kind == KIND_PHOTO else "job_videos", job, ymd))


def plan_days(plan: "Plan") -> list[dict]:
    """The days of capture of what a plan brings in, with how many of each kind."""
    days: dict[str, dict] = {}
    for i in plan.items:
        if i.kind in (KIND_PHOTO, KIND_VIDEO) and i.action in ("copy", "adopt") and i.capture \
                and not clock_unset(i.capture):
            row = days.setdefault(i.capture[:10], {"day": i.capture[:10], "photos": 0, "videos": 0})
            row["photos" if i.kind == KIND_PHOTO else "videos"] += 1
    return [days[d] for d in sorted(days)]


def plan_undated(plan: "Plan") -> dict:
    """What a plan brings in from a camera whose clock was not set, with how many of each
    kind. For a job, it is filed under the job's date."""
    lost = [i for i in plan.items if i.action in ("copy", "adopt") and clock_unset(i.capture)]
    return {"photos": sum(1 for i in lost if i.kind == KIND_PHOTO),
            "videos": sum(1 for i in lost if i.kind == KIND_VIDEO)}


def _already_named(pattern: str, ymd: tuple[int, int, int], stem: str) -> bool:
    """True when a file already has the name the pattern would give it, so that renaming
    is skipped: it starts with eight digits and a dash or an underscore, or it already
    carries what this pattern writes around the name for that day."""
    if _DATED.match(stem):
        return True
    mark = "\x00"
    before, _, after = format_date_pattern(pattern, *ymd, current_filename=mark).partition(mark)
    return bool(before or after) and len(stem) > len(before) + len(after) \
        and stem.startswith(before) and stem.endswith(after)


def _name_group(lead: SourceFile, to_copy: list[SourceFile], side: list[SourceFile],
                items: dict[str, PlanItem], folder: tuple[str, ...],
                ymd: tuple[int, int, int], settings: Settings, namer: _Namer,
                ledger: Ledger) -> None:
    """Give every file of a shot the same new base name, bumping to -2 on a real conflict."""
    names = settings["names"]
    stem = lead.stem
    # Renaming is switched on or off per kind. Off: the camera's name is kept, and the
    # files that travel with the photo or the clip keep theirs too.
    kind = "photo" if lead.kind == KIND_PHOTO else "video"
    pattern = names[kind] if names[f"rename_{kind}s"] else ""
    if pattern and not _already_named(pattern, ymd, stem):      # never a second date
        stem = format_date_pattern(pattern, *ymd, current_filename=lead.stem)
    stem = safe_component(stem)
    keep_side = [s for s in side if _travels(s, settings)]
    copied = {m.rel for m in to_copy}
    travellers = to_copy + [s for s in keep_side if s.parent_rel in copied]
    n = 1
    while True:
        candidate = stem if n == 1 else f"{stem}-{n}"
        states = {}
        for m in travellers:
            dest = "/".join((*folder, candidate + member_suffix(m, lead.stem)))
            states[m.rel] = (dest, namer.state(dest, m))
        if all(st != "different" for _, st in states.values()) or n > 999:
            break
        n += 1
    for m in travellers:
        dest, st = states[m.rel]
        namer.claim(dest)
        if m.kind == KIND_SIDECAR:
            item = PlanItem(rel=m.rel, kind=m.kind, size=m.size, status="new", action="copy",
                            capture="", camera="", file=m)
            row = ledger.find_file(m.quick_fp, m.size)
            if row is not None:
                m.file_id = int(row["id"])
            items[m.rel] = item
        item = items[m.rel]
        item.dest_rel = dest
        if st == "same":
            item.action, item.reason = "adopt", "the same file is already there"
        if n > 1:
            item.warnings.append(f"another file already has that name: saved as -{n}")
    for s in side:
        if s.rel not in items and s in keep_side and s.parent_rel not in copied:
            pass     # its photo is not copied in this run, so the sidecar stays put too


def _late_recorded(s: SourceFile, clip: SourceFile, ledger: Ledger, volume_key: str,
                   dest_root: Path, namer: _Namer) -> PlanItem | None:
    """A sound or flight file whose clip is on the working drive already, and which is not:
    its own copy failed. It goes beside the clip, wherever that is now. None when there is
    nothing to do."""
    if not s.quick_fp or clip.file_id is None:
        return None
    row = ledger.find_file(s.quick_fp, s.size)
    if row is not None:
        s.file_id = int(row["id"])
        if ledger.status_of(s.file_id) == "imported" and _working_copy_seen(
                ledger, s.file_id, volume_key, dest_root):
            return None
    for c in ledger.copies_of(clip.file_id):
        if c["role"] not in WORKING_ROLES or c["state"] not in PRESENT_STATES \
                or c["volume_key"] != volume_key:
            continue
        beside = PurePosixPath(c["rel"])
        if not os.path.lexists(dest_root.joinpath(*beside.parts)):
            continue
        n = 1
        while True:
            stem = beside.stem if n == 1 else f"{beside.stem}-{n}"
            dest = str(beside.with_name(stem + member_suffix(s, clip.stem)))
            state = namer.state(dest, s)
            if state != "different" or n > 999:
                break
            n += 1
        namer.claim(dest)
        item = PlanItem(rel=s.rel, kind=s.kind, size=s.size, status="new",
                        action="adopt" if state == "same" else "copy", capture="", camera="", file=s)
        item.dest_rel = dest
        if state == "same":
            item.reason = "the same file is already there"
        if n > 1:
            item.warnings.append(f"another file already has that name: saved as -{n}")
        return item
    return None


def _travels(sidecar: SourceFile, settings: Settings) -> bool:
    """Does this small file go with its photo or clip? A clip's XML, from any camera,
    only when asked for."""
    return sidecar.ext != "XML" or bool(settings["names"]["keep_clip_xml"])


def _summary(plan: Plan, pick_groups: int, aux_count: int, inbox: tuple[str, ...],
             settings: Settings, sidecars: dict[str, list[SourceFile]] | None = None) -> dict:
    sidecars = sidecars or {}
    primaries = [i for i in plan.items if i.kind in (KIND_PHOTO, KIND_VIDEO)]
    going = [i for i in primaries if i.action in ("copy", "blocked", "adopt")]
    old_out = [i for i in primaries if i.status == "old" and i.action == "skip"]
    copying = [i for i in plan.items if i.action == "copy"]
    to_import_prefix = "/".join((*inbox, *settings.folder("to_import"))) + "/"
    to_cull_prefix = "/".join((*inbox, *settings.folder("to_cull"))) + "/"
    captures = sorted(i.capture for i in going if i.capture and not clock_unset(i.capture))

    def n(kind: str, **match) -> int:
        return sum(1 for i in primaries if i.kind == kind
                   and all(getattr(i, k) == v for k, v in match.items()))

    def of_kind(kind: str) -> dict:
        """The same numbers as below, for photos alone or for videos alone."""
        return {
            "new": sum(1 for i in going if i.kind == kind),
            "with_marks": sum(1 for i in going if i.kind == kind and i.is_pick),
            "already_imported": n(kind, status="imported"),
            "old_left_out": n(kind, status="old", action="skip"),
            "seen_not_kept": n(kind, status="seen_not_kept", action="skip"),
            "lost_track": n(kind, status="lost_track", action="skip"),
            "changed": n(kind, status="changed"),
            "unreadable": n(kind, status="unreadable"),
        }

    def with_sidecars(items: list[PlanItem]) -> int:
        """Photos and videos, plus the small files that travel with them."""
        return len(items) + sum(1 for i in items for s in sidecars.get(i.rel, [])
                                if _travels(s, settings))

    def coming(items: list[PlanItem]) -> dict:
        """The same count, said in its parts: a screen that shows "517 files" under
        "486 photos, 1 video" must be able to say what the other 30 are."""
        files = with_sidecars(items)
        return {"photos": sum(1 for i in items if i.kind == KIND_PHOTO),
                "videos": sum(1 for i in items if i.kind == KIND_VIDEO),
                "sidecars": files - len(items), "files": files}

    now, older = coming(going), coming(old_out)
    return {
        "label": card_label(plan.source, [i.file for i in plan.items if i.file]),
        "photos_new": sum(1 for i in going if i.kind == KIND_PHOTO),
        "videos_new": sum(1 for i in going if i.kind == KIND_VIDEO),
        "photo_shots_with_marks": pick_groups,
        "to_cull": sum(1 for i in going if i.dest_rel.startswith(to_cull_prefix)),
        "to_import": sum(1 for i in going if i.dest_rel.startswith(to_import_prefix)),
        "already_imported": sum(1 for i in primaries if i.status == "imported"),
        "seen_not_kept": sum(1 for i in primaries if i.status == "seen_not_kept" and i.action == "skip"),
        "old_left_out": sum(1 for i in primaries if i.status == "old" and i.action == "skip"),
        "lost_track": sum(1 for i in primaries if i.status == "lost_track" and i.action == "skip"),
        "changed": sum(1 for i in primaries if i.status == "changed"),
        "unreadable": sum(1 for i in primaries if i.status == "unreadable"),
        "blocked": sum(1 for i in plan.items if i.action == "blocked"),
        "renamed_for_conflict": sum(1 for i in plan.items if any("saved as -" in w for w in i.warnings)),
        "sidecars": sum(1 for i in copying if i.kind == KIND_SIDECAR),
        "files_to_copy": len(copying),
        "bytes_to_copy": sum(i.size for i in copying),
        "from": captures[0][:10] if captures else "",
        "to": captures[-1][:10] if captures else "",
        "cameras": sorted({i.camera for i in going if i.camera}),
        "photos_on_card": sum(1 for i in primaries if i.kind == KIND_PHOTO),
        "videos_on_card": sum(1 for i in primaries if i.kind == KIND_VIDEO),
        "other_files_on_card": aux_count,
        "by_kind": {KIND_PHOTO: of_kind(KIND_PHOTO), KIND_VIDEO: of_kind(KIND_VIDEO)},
        # What comes in as the plan stands, and what would if the older photos it
        # leaves out came too. Counted in files, sidecars included.
        "files_coming": now["files"],
        "files_coming_with_old": now["files"] + older["files"],
        "coming": now,
        "coming_with_old": {k: now[k] + older[k] for k in now},
    }


# ---- a preview of the layout --------------------------------------------------------

class _NoDrive:
    """Stands in for the platform when a plan is made for no drive at all."""

    def free_space(self, path: Path) -> int:
        raise OSError("no drive")

    def open_read(self, path: Path):
        raise OSError("no drive")


def _sample(rel: str, kind: str, capture: str, make: str, model: str, rating: int | None = None,
            ) -> SourceFile:
    name = PurePosixPath(rel).name
    stem, _, ext = name.rpartition(".")
    return SourceFile(rel=rel, path=Path(rel), size=1, mtime_ns=0, kind=kind, ext=ext.upper(),
                      stem=stem, quick_fp=f"sample:{rel}",
                      meta=Meta(make=make, model=model, serial="SAMPLE", capture=capture,
                                subsec=True, time_source="exif", rating=rating))


def preview_layout(settings: Settings, place: str = "Place", today: date | None = None) -> dict:
    """Where a sample photo, a pick and two clips would go with these settings, and what
    a new project folder would be called.

    The real planner places four imaginary files on a drive that does not exist, so
    what is shown can never differ from what an import does. Reads and writes nothing.
    """
    from .ledger import Ledger

    today = today or date.today()
    stamp = today.isoformat()
    nowhere = Path(os.devnull) / "muninn-preview"         # cannot exist on any system
    source = Source(root=Path(os.devnull) / "muninn-sample-card", id="sample", label="")
    files = [
        _sample("DCIM/100MSDCF/DSC00001.ARW", KIND_PHOTO, f"{stamp}T10:00:00.100", "SONY",
                "ILCE-7M4"),
        _sample("DCIM/100MSDCF/DSC00002.ARW", KIND_PHOTO, f"{stamp}T10:00:05.200", "SONY",
                "ILCE-7M4", rating=5),
        _sample("PRIVATE/M4ROOT/CLIP/C0001.MP4", KIND_VIDEO, f"{stamp}T10:05:00.000", "SONY",
                "ILCE-7M4"),
        _sample("DCIM/100GOPRO/GX010001.MP4", KIND_VIDEO, f"{stamp}T11:00:00.000", "GoPro",
                "HERO12 Black"),
    ]
    ledger = Ledger(None)
    try:
        def plan(**options) -> Plan:
            return build_plan(source, files, settings, ledger, _NoDrive(), nowhere, None,
                              PlanOptions(include_old=True, **options), today)

        import_plan = plan(already_culled=True)
        culled = {i.rel: i.dest_rel for i in import_plan.items}
        loose = {i.rel: i.dest_rel for i in plan(already_culled=False).items}
        backup = plan(mode=MODE_BACKUP).summary.get("folder", "")
    finally:
        ledger.close()
    # The words of your own take their example, or their name, in the example.
    sample = {w["name"]: w["example"] or w["name"].upper() for w in settings.own_words()
              if w["name"] in settings.word_names()}
    project = project_folder_name(settings, today.year, today.month, place or "Place",
                                  today.day, sample)
    return {
        "day": stamp,
        # The folder of that day inside the videos, so that a screen can tell it from a
        # camera's folder without working it out by itself.
        "day_folder": _day_folder(settings, (today.year, today.month, today.day)),
        "photo": loose["DCIM/100MSDCF/DSC00001.ARW"],
        "pick": culled["DCIM/100MSDCF/DSC00002.ARW"],
        "video": culled["PRIVATE/M4ROOT/CLIP/C0001.MP4"],
        "action_video": culled["DCIM/100GOPRO/GX010001.MP4"],
        "card_backup": backup,
        # A project folder as "New project folder" would make it today, and the two
        # empty folders it is given. Both are empty when the settings have none.
        "project_folders": bool(settings["folders"]["project_folders"]),
        "project_folder": project if settings["folders"]["project_folders"] else "",
        "project_subfolders": project_subfolders(settings, project, today.year, today.month,
                                                 today.day, place or "Place", extra=False,
                                                 words=sample)
        if settings["folders"]["project_folders"] else [],
        # What each folder the settings add to a project folder becomes, line for line.
        "project_extra": project_extra_folders(settings, project, today.year, today.month,
                                               today.day, place or "Place", sample)
        if settings["folders"]["project_folders"] else [],
    }


def project_folder_name(settings: Settings, year: int, month: int, project: str = "",
                        day: int = 0, words: dict | None = None) -> str:
    """The name of a project folder of that month, as a path inside the working drive:
    one name, or the folders that lead to it when the pattern holds a "/" ("2026/12
    Lisbon"). The project is a word the person types, and may be left empty: the
    folder is then the date alone. ``words`` are the words of the settings, such as
    {"location": "PT"}. ``day`` is for a pattern that names one."""
    typed = typed_words(project, words)
    parts = [safe_component(p) for p in month_folder_parts(
        settings["folders"]["month_folder"], year, month, typed.pop("project"), day, typed)]
    return "/".join(p for p in parts if p) or f"{year:04d}-{month:02d}"


def _check_never_into_source(plan: Plan) -> None:
    """A run must never write inside the card or folder it reads from."""
    src = Path(os.path.realpath(plan.source.root))
    for item in plan.items:
        if item.action != "copy" or not item.dest_rel:
            continue
        dest = Path(os.path.realpath(plan.dest_root.joinpath(*PurePosixPath(item.dest_rel).parts)))
        if dest == src or src in dest.parents:
            item.action = "blocked"
            item.reason = "the destination is inside the source"
            if not any(n["type"] == "destination_inside_source" for n in plan.needs):
                plan.needs.append({"type": "destination_inside_source"})


# Room kept free on a drive: a full drive is a bad place to discover a problem.
ROOM_SPARE = 256 * 1024 * 1024


def plan_needs_bytes(plan: Plan) -> int:
    """What a plan would write: the files it copies."""
    return sum(i.size for i in plan.items if i.action == "copy")


def room_fits(needed: int, free: int) -> bool:
    return not needed or needed + ROOM_SPARE <= free


def _check_space(plan: Plan, adapter: PlatformAdapter) -> None:
    needed = plan_needs_bytes(plan)
    try:
        free = adapter.free_space(plan.dest_root)
    except OSError:
        return
    plan.summary["free_space"] = free
    if not room_fits(needed, free):
        plan.needs.append({"type": "space", "needed": needed, "free": free})
