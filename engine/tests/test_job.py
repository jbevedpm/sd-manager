"""A clean import for a job (decision 60): client, job, day of capture and camera."""

import json
import unicodedata
from datetime import date
from pathlib import Path

import pytest

from helpers import World, damage
from muninn.config import Settings, deep_merge, load_profile, unknown_keys
from muninn.errors import ConfigError
from muninn.model import Meta
from muninn.planner import PlanOptions

SHIPPED = load_profile(Path(__file__).resolve().parents[2] / "profiles" / "sd-manager.json")
TEAM = deep_merge(SHIPPED, {"clients": [
    {"name": "Café Luna", "acronym": "LUN"}, {"name": "Estudio Norte", "acronym": "NOR"},
    {"name": "Río & Sol", "acronym": "RYS"}, {"name": "Faro", "acronym": "FAR"}]})
JOB = {"client": "Café Luna", "name": "jornada fin de año", "date": "2026-12-24"}
HOME = "Café Luna/2026/12_Diciembre/jornada fin de año"


def _world(tmp_path, **more):
    return World(tmp_path, profile=deep_merge(TEAM, more), today=date(2026, 12, 24))


def _clip(world, name, capture, model="Canon EOS R6", make="Canon", folder="DCIM/100CANON"):
    return world.card._write(f"{folder}/{name}", 20000, Meta(
        make=make, model=model, serial="1", capture=capture, time_source="quicktime"))


def _photo(world, name, capture, **kw):
    return world.card.photo(name, capture, make="Canon", model="Canon EOS R6",
                            folder=kw.pop("folder", "DCIM/100CANON"), **kw)


def _report(world):
    return world.engine.safe_to_format(world.engine.scan(world.card_root))


def test_the_profile_is_whole():
    assert unknown_keys(SHIPPED) == []
    issues = Settings(SHIPPED).issues()
    assert [i["field"] for i in issues] == ["working_drive"]     # chosen on each Mac


def test_the_app_comes_with_no_client():
    """The program is public: the clients of whoever uses it stay in their own settings."""
    assert SHIPPED["clients"] == []


def test_the_folders_are_the_ones_of_the_brief(tmp_path):
    world = _world(tmp_path)
    _photo(world, "IMG_0001.CR3", "2026-12-24T18:00:00.000")
    _clip(world, "MVI_0002.MP4", "2026-12-24T18:05:00")
    before = world.files_under(world.card_root)
    _, plan, result = world.import_card(job=JOB)
    assert result["state"] == "completed"
    assert world.files_under(world.work) == [
        f"{HOME}/LUN_2026-12-24_Fotos/20261224-IMG_0001.CR3",
        f"{HOME}/LUN_2026-12-24_Videos/Canon EOS R6/20261224-MVI_0002.MP4"]
    assert plan.summary["job"]["folder"] == HOME and not plan.summary["job"]["exists"]
    assert world.files_under(world.card_root) == before


def test_nothing_runs_before_the_job_is_answered(tmp_path):
    world = _world(tmp_path)
    _photo(world, "IMG_0001.CR3", "2026-12-24T18:00:00.000", rating=5)
    _photo(world, "IMG_0002.CR3", "2026-12-25T01:00:00.000")
    plan = world.engine.plan(world.engine.scan(world.card_root))
    assert not plan.ready
    need = plan.needs[0]
    assert need["type"] == "job" and need["date"] == "2026-12-24"
    assert [d["day"] for d in need["days"]] == ["2026-12-24", "2026-12-25"]
    assert [c["acronym"] for c in need["clients"]] == ["LUN", "NOR", "RYS", "FAR"]
    assert world.files_under(world.work) == []


def test_a_job_past_midnight_and_past_the_year_stays_in_one_place(tmp_path):
    world = _world(tmp_path)
    _photo(world, "IMG_0001.CR3", "2026-12-31T23:59:00.000")
    _photo(world, "IMG_0002.CR3", "2027-01-01T00:10:00.000")
    world.import_card(job={**JOB, "date": "2026-12-31"})
    assert world.files_under(world.work) == [
        f"{HOME}/LUN_2026-12-31_Fotos/20261231-IMG_0001.CR3",
        f"{HOME}/LUN_2027-01-01_Fotos/20270101-IMG_0002.CR3"]


def test_a_second_card_joins_the_job_and_replaces_nothing(tmp_path):
    world = _world(tmp_path)
    first = _photo(world, "IMG_0001.CR3", "2026-12-24T18:00:00.000")
    world.import_card(job=JOB)
    kept = f"{HOME}/LUN_2026-12-24_Fotos/20261224-IMG_0001.CR3"
    bytes_before = (world.work / kept).read_bytes()
    first.unlink()                                       # another card, the same file name
    _photo(world, "IMG_0001.CR3", "2026-12-24T20:00:00.000")
    need = world.engine.plan(world.engine.scan(world.card_root)).needs[0]
    assert need["recent"][0]["folder"] == HOME and need["recent"][0]["here"]
    _, plan, result = world.import_card(job={k: need["recent"][0][k] for k in JOB})
    assert result["failed"] == 0 and plan.summary["job"]["exists"]
    assert (world.work / kept).read_bytes() == bytes_before
    assert world.files_under(world.work) == [
        f"{HOME}/LUN_2026-12-24_Fotos/20261224-IMG_0001-2.CR3", kept]


@pytest.mark.parametrize("client,acronym", [("Café Luna", "LUN"), ("Río & Sol", "RYS")])
def test_accents_and_signs_make_one_folder(tmp_path, client, acronym):
    world = _world(tmp_path)
    _photo(world, "IMG_0001.CR3", "2026-12-24T18:00:00.000")
    split = unicodedata.normalize("NFD", client)         # as macOS may hand it over
    plan = world.engine.plan(world.engine.scan(world.card_root), PlanOptions(
        job={"client": split, "name": unicodedata.normalize("NFD", "acción / día 1"),
             "date": "2026-12-24"}))
    assert plan.summary["job"]["folder"] == f"{client}/2026/12_Diciembre/acción día 1"
    assert plan.items[0].dest_rel.split("/")[4] == f"{acronym}_2026-12-24_Fotos"


def test_a_client_of_one_job_needs_no_settings(tmp_path):
    world = _world(tmp_path)
    _photo(world, "IMG_0001.CR3", "2026-12-24T18:00:00.000")
    once = {"client": "Casa Pérez", "acronym": "cpz", "name": "casamiento", "date": "2026-12-24"}
    world.import_card(job=once)
    assert world.files_under(world.work) == [
        "Casa Pérez/2026/12_Diciembre/casamiento/CPZ_2026-12-24_Fotos/20261224-IMG_0001.CR3"]
    assert "Casa Pérez" not in [c["name"] for c in world.engine.settings.clients()]
    assert world.engine.jobs()[0]["acronym"] == "CPZ"     # offered again for the next card


@pytest.mark.parametrize("change,reason", [
    ({"client": "Nadie"}, "job_client"), ({"client": "Nadie", "acronym": "N"}, "job_acronym"),
    ({"client": "Nadie", "acronym": "LUN"}, "job_acronym_taken"),
    ({"name": " / "}, "job_name"), ({"name": ".."}, "job_name"), ({"date": "24/12"}, "job_date")])
def test_an_answer_that_cannot_be_used_is_refused(tmp_path, change, reason):
    world = _world(tmp_path)
    _photo(world, "IMG_0001.CR3", "2026-12-24T18:00:00.000")
    with pytest.raises(ConfigError) as err:
        world.engine.plan(world.engine.scan(world.card_root), PlanOptions(job={**JOB, **change}))
    assert err.value.details["ui_reason"] == reason
    assert world.files_under(world.work) == []


def test_two_clients_cannot_share_an_acronym():
    data = deep_merge(TEAM, {"clients": [{"name": "A", "acronym": "ABC"}, {"name": "B", "acronym": "abc"},
                                        {"name": "C", "acronym": "X"}, {"name": "", "acronym": "ZZ"}]})
    codes = {i["field"]: i["code"] for i in Settings(data).issues()}
    assert codes["clients.1"] == "client_twice" and codes["clients.2"] == "client_acronym"
    assert codes["clients.3"] == "client_name"


def test_yellow_then_green(tmp_path):
    world = _world(tmp_path)
    _photo(world, "IMG_0001.CR3", "2026-12-24T18:00:00.000")
    _clip(world, "MVI_0002.MP4", "2026-12-24T18:05:00")
    red = _report(world)
    assert red["state"] == "red" and [m["rel"] for m in red["missing"]] == [
        "DCIM/100CANON/IMG_0001.CR3", "DCIM/100CANON/MVI_0002.MP4"]
    world.import_card(job=JOB)
    yellow = _report(world)
    assert yellow["state"] == "yellow" and not yellow["safe"]
    _, _, copied = world.copy_card()
    assert copied["failed"] == 0
    assert world.files_under(world.backup) == world.files_under(world.work)
    green = _report(world)
    assert green["state"] == "green" and green["safe"] and green["missing"] == []
    world.adapter.unplug("BACKUP")                       # away: it cannot be seen, so yellow
    assert _report(world)["state"] == "yellow"


def test_yellow_without_any_hdd(tmp_path):
    world = _world(tmp_path, backup_drive={"name": "", "uuid": "", "path": ""})
    _photo(world, "IMG_0001.CR3", "2026-12-24T18:00:00.000")
    _, _, result = world.import_card(job=JOB)
    assert result["card_copy"] is None
    report = _report(world)
    assert report["state"] == "yellow" and not report["safe"]


@pytest.mark.parametrize("with_hdd", [False, True])
def test_a_file_gone_from_the_ssd_is_named_and_is_never_yellow_or_green(tmp_path, with_hdd):
    world = _world(tmp_path)
    for n in range(1, 9):
        _photo(world, f"IMG_000{n}.CR3", f"2026-12-24T18:00:0{n}.000")
    world.import_card(job=JOB)
    if with_hdd:
        world.copy_card()
    for n in range(1, 8):
        (world.work / HOME / "LUN_2026-12-24_Fotos" / f"20261224-IMG_000{n}.CR3").unlink()
    report = _report(world)
    assert report["state"] == "red" and not report["safe"]
    gone = [m["rel"] for m in report["missing"] if m["code"] == "working_gone"]
    assert gone == [f"DCIM/100CANON/IMG_000{n}.CR3" for n in range(1, 8)]    # all, not five
    assert {"code": "working_gone", "count": 7} in report["why"]


def test_an_ssd_that_is_away_is_never_yellow_or_green(tmp_path):
    world = _world(tmp_path)
    _photo(world, "IMG_0001.CR3", "2026-12-24T18:00:00.000")
    world.import_card(job=JOB)
    world.copy_card()
    world.adapter.unplug("WORK")
    assert _report(world)["state"] == "red"


def test_a_photo_moved_on_the_ssd_is_found_again(tmp_path):
    world = _world(tmp_path)
    _photo(world, "IMG_0001.CR3", "2026-12-24T18:00:00.000")
    world.import_card(job=JOB)
    photos = world.work / HOME / "LUN_2026-12-24_Fotos"
    (photos / "elegidas").mkdir()
    (photos / "20261224-IMG_0001.CR3").rename(photos / "elegidas" / "20261224-IMG_0001.CR3")
    world.engine.reconcile()
    assert _report(world)["state"] == "yellow"


def test_a_damaged_copy_is_never_yellow(tmp_path):
    world = _world(tmp_path)
    _photo(world, "IMG_0001.CR3", "2026-12-24T18:00:00.000")
    _, _, result = world.import_card(job=JOB)
    damage(world.work / HOME / "LUN_2026-12-24_Fotos" / "20261224-IMG_0001.CR3")
    world.engine.verify_session(result["id"])
    assert _report(world)["state"] == "red"


def test_each_model_has_its_folder_and_an_unknown_one_is_said(tmp_path):
    world = _world(tmp_path)
    _clip(world, "GX010001.MP4", "2026-12-24T18:00:00", "HERO13 Black", "GoPro", "DCIM/100GOPRO")
    _clip(world, "GS010002.360", "2026-12-24T18:01:00", "GoPro Max", "GoPro", "DCIM/100GOPRO")
    _clip(world, "DJI_0003.MP4", "2026-12-24T18:02:00", "", "", "DCIM/DJI_001")
    world.import_card(job=JOB)
    assert {f.split("/")[5] for f in world.files_under(world.work)} == {
        "GoPro HERO13 Black", "GoPro Max", "Cámara sin identificar"}


def test_the_job_survives_an_interruption(tmp_path):
    world = _world(tmp_path)
    for n in (1, 2):
        _photo(world, f"IMG_000{n}.CR3", f"2026-12-24T18:00:0{n}.000")
    plan = world.engine.plan(world.engine.scan(world.card_root), PlanOptions(job=JOB))
    stops = iter([False, True])
    out = world.engine.run(plan, cancel=lambda: next(stops, True))
    assert out["state"] == "cancelled" and _report(world)["state"] == "red"
    world.restart()
    assert world.engine.resume(out["id"])["state"] == "completed"
    assert len(world.files_under(world.work)) == 2 and _report(world)["state"] == "yellow"
    json.dumps(world.engine.overview())                  # what the window asks for


def test_the_folders_are_shown_while_the_job_is_typed(tmp_path):
    world = _world(tmp_path)
    days = [{"day": "2026-12-24", "photos": 3, "videos": 1}, {"day": "2026-12-25", "photos": 2, "videos": 0}]
    shown = world.engine.job_folder(JOB, days)
    assert shown["job"]["folder"] == HOME and not shown["exists"] and shown["problem"] == ""
    assert [(f["path"], f["files"], f["new"]) for f in shown["folders"]] == [
        (f"{HOME}/LUN_2026-12-24_Fotos", 3, True), (f"{HOME}/LUN_2026-12-24_Videos", 1, True),
        (f"{HOME}/LUN_2026-12-25_Fotos", 2, True)]
    assert world.engine.job_folder({**JOB, "name": ""}, days)["problem"] == "job_name"
    assert world.engine.job_folder({**JOB, "client": "Nadie"}, days)["problem"] == "job_client"
    assert world.files_under(world.work) == []


def test_an_earlier_card_brought_in_later_is_taken_whole(tmp_path):
    world = _world(tmp_path)
    first = _photo(world, "IMG_0009.CR3", "2026-12-24T22:00:00.000")
    world.import_card(job=JOB)
    first.unlink()
    _photo(world, "IMG_0001.CR3", "2026-12-20T09:00:00.000")      # the other camera, days before
    _, plan, result = world.import_card(job=JOB)
    assert plan.summary["old_left_out"] == 0 and result["done"] == 1
    assert _report(world)["state"] == "yellow"
