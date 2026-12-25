"""The cameras tried (decision 63): what their clips say, and the flight file of a drone.

The records are what ExifTool 13.68 read from one real file of each camera."""

import pytest

from muninn.metadata import clock_unset, meta_from_exif
from muninn.planner import PlanOptions
from test_job import TEAM, HOME, JOB, _clip, _photo, _report, _world

DJI = "DCIM/DJI_001"


def _read(name, **tags):
    return meta_from_exif({"SourceFile": f"/Volumes/CARD/DCIM/X/{name}", **tags}, is_video=True)


@pytest.mark.parametrize("name, utc, encoder, local, zone", [
    ("DJI_20260825105744_0004_D.MP4", "2026:08:25 13:57:45", "DJI OsmoPocket3",
     "2026-08-25T10:57:44", "-03:00"),
    ("DJI_20260929095331_0005_D.MP4", "2026:09:29 14:53:31", "DJI Air3s",
     "2026-09-29T09:53:31", "-05:00"),
    # Filmed at night: the UTC time is already the next day.
    ("DJI_20261224223000_0001_D.MP4", "2026:12:25 01:30:00", "DJI Air3s",
     "2026-12-24T22:30:00", "-03:00"),
])
def test_a_dji_clip_has_its_camera_and_the_camera_s_own_time(name, utc, encoder, local, zone):
    meta = _read(name, CreateDate=utc, MediaCreateDate=utc, Encoder=encoder)
    assert (meta.make, meta.model, meta.capture, meta.offset) == ("DJI", encoder, local, zone)


@pytest.mark.parametrize("name", ["asado.MP4", "DJI_0004.MP4", "DJI_20260301120007_0004_D.MP4",
                                  "DJI_20261399999999_0004_D.MP4"])
def test_a_name_that_does_not_fit_the_clip_is_not_believed(name):
    meta = _read(name, CreateDate="2026:08:25 13:57:45", Encoder="DJI Air3s")
    assert (meta.capture, meta.offset) == ("2026-08-25T13:57:45", "")


def test_a_gopro_clip_names_its_maker():
    meta = _read("GX010153.MP4", Model="HERO13 Black", CameraSerialNumber="C1",
                 CreationDate="2026:07:14 15:14:01", CreateDate="2026:07:14 18:14:01")
    assert (meta.make, meta.model, meta.capture) == ("GoPro", "HERO13 Black", "2026-07-14T15:14:01")


def test_an_encoder_alone_makes_no_other_camera():
    meta = _read("export.MP4", CreateDate="2026:07:14 18:14:01", Encoder="Lavf60.3.100")
    assert (meta.make, meta.model) == ("", "")


def test_each_camera_has_a_folder_people_can_read(tmp_path):
    world = _world(tmp_path)
    for n, (make, model) in enumerate([("DJI", "DJI Air3s"), ("DJI", "DJI OsmoPocket3"),
                                       ("GoPro", "HERO13 Black"), ("FUJIFILM", "X100V"),
                                       ("Canon", "Canon EOS R6")]):
        _clip(world, f"A{n}.MP4", "2026-12-24T18:00:00", make=make, model=model)
    world.import_card(job=JOB)
    assert sorted(p.split("/")[5] for p in world.files_under(world.work)) == [
        "Canon EOS R6", "DJI Air 3S", "DJI Osmo Pocket 3", "Fujifilm X100V", "GoPro HERO13 Black"]


# ---- a camera whose clock was never set ---------------------------------------------------

def test_a_clock_that_was_not_set():
    assert clock_unset("2000-01-25T19:14:22") and clock_unset("1980-01-01T00:00:00")
    assert not clock_unset("2016-08-25T10:00:00") and not clock_unset("")


def test_a_clip_with_no_real_date_goes_with_the_date_of_the_job(tmp_path):
    world = _world(tmp_path)
    _clip(world, "DJI_20000125191422_0013_D.MP4", "2000-01-25T19:14:22", folder=DJI,
          make="DJI", model="DJI OsmoPocket3")
    _photo(world, "IMG_0001.CR3", "2026-12-25T01:00:00.000")
    scan = world.engine.scan(world.card_root)
    assert (scan.summary()["from"], scan.summary()["to"]) == ("2026-12-25", "2026-12-25")
    need = world.engine.plan(scan).needs[0]
    assert need["date"] == "2026-12-25" and [d["day"] for d in need["days"]] == ["2026-12-25"]
    assert need["undated"] == {"photos": 0, "videos": 1}
    shown = world.engine.job_folder(JOB, need["days"], need["undated"])
    assert [(f["path"].split("/")[-1], f["files"]) for f in shown["folders"]] == [
        ("LUN_2026-12-24_Videos", 1), ("LUN_2026-12-25_Fotos", 1)]
    world.import_card(job=JOB)
    assert (f"{HOME}/LUN_2026-12-24_Videos/DJI Osmo Pocket 3/"
            "20261224-DJI_20000125191422_0013_D.MP4") in world.files_under(world.work)


# ---- the flight of a drone's clip -----------------------------------------------------------

def _drone(world, n=1, srt=True):
    stem = f"DJI_2026122418000{n}_000{n}_D"
    _clip(world, f"{stem}.MP4", f"2026-12-24T18:00:0{n}", make="DJI", model="DJI Air3s", folder=DJI)
    (world.card_root / DJI / f"{stem}.LRF").write_bytes(b"proxy" * 50)
    if srt:
        (world.card_root / DJI / f"{stem}.SRT").write_text(f"{n}\n00:00 --> 00:01\n[iso: 100]\n" * 40)
    return f"{HOME}/LUN_2026-12-24_Videos/DJI Air 3S/20261224-{stem}"


def test_the_flight_goes_with_its_clip_and_the_proxy_stays(tmp_path):
    world = _world(tmp_path)
    clip = _drone(world)
    before = world.files_under(world.card_root)
    _, _, result = world.import_card(job=JOB)
    assert result["state"] == "completed"
    assert world.files_under(world.work) == [f"{clip}.MP4", f"{clip}.SRT"]
    assert world.files_under(world.card_root) == before
    assert _report(world)["state"] == "yellow"
    world.copy_card()                                    # the HDD gets the flight as well
    assert world.files_under(world.backup) == world.files_under(world.work)
    assert _report(world)["state"] == "green"
    (world.backup / f"{clip}.SRT").unlink()
    assert _report(world)["state"] == "yellow"


@pytest.mark.parametrize("ext", ["SRT", "WAV"])
def test_a_flight_or_a_sound_that_was_not_copied_keeps_the_card_red(tmp_path, ext):
    """The failure this guards against: "safe to format" while the only copy of a flight or
    of a sound is on the card. The next import brings it, beside its clip."""
    world = _world(tmp_path)
    clip = _drone(world, srt=False)
    side = f"{DJI}/DJI_20261224180001_0001_D.{ext}"
    (world.card_root / side).write_bytes(b"recorded" * 500)
    scan = world.engine.scan(world.card_root)
    world.adapter.fail_read[side.split("/")[-1]] = 0
    plan = world.engine.plan(scan, PlanOptions(job=JOB))
    result = world.engine.run(plan)
    world.adapter.fail_read.clear()
    assert result["failed"] == 1 and world.files_under(world.work) == [f"{clip}.MP4"]
    report = _report(world)
    assert report["state"] == "red"
    assert [m["rel"] for m in report["missing"] if m["code"] == "never_imported"] == [side]
    _, plan, _ = world.import_card(job={**JOB, "name": "otra respuesta"})
    assert plan.summary["files_to_copy"] == 1
    assert world.files_under(world.work) == [f"{clip}.MP4", f"{clip}.{ext}"]
    assert _report(world)["state"] == "yellow"
    _, plan, _ = world.import_card(job=JOB)
    assert plan.summary["files_to_copy"] == 0


def test_a_flight_deleted_from_the_disk_is_red(tmp_path):
    world = _world(tmp_path)
    clip = _drone(world)
    world.import_card(job=JOB)
    (world.work / f"{clip}.SRT").unlink()
    assert _report(world)["state"] == "red"


def test_the_flight_of_a_clip_you_left_out_does_not_hold_the_card(tmp_path):
    world = _world(tmp_path)
    _drone(world, 1)
    _drone(world, 2)
    world.import_card(job=JOB, leave_out=[f"{DJI}/DJI_20261224180002_0002_D.MP4"])
    world.engine.mark_left_out(world.engine.scan(world.card_root),
                               [f"{DJI}/DJI_20261224180002_0002_D.MP4"])
    report = _report(world)
    assert report["state"] == "yellow" and report["counts"]["not_kept"] == 1


def test_a_flight_with_no_clip_is_not_waited_for(tmp_path):
    world = _world(tmp_path)
    _photo(world, "IMG_0001.CR3", "2026-12-24T18:00:00.000")
    (world.card_root / DJI).mkdir(parents=True)
    (world.card_root / DJI / "DJI_0009.SRT").write_text("alone")
    world.import_card(job=JOB)
    assert _report(world)["state"] == "yellow"
