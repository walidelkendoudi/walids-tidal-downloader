from pathlib import Path


def matches_existing_track(path, track):
    path = Path(path)

    if not path.is_file():
        return False

    expected_isrc = getattr(track, "isrc", None)
    expected_explicit = getattr(track, "explicit", None)

    if not expected_isrc:
        return False

    try:
        if path.suffix.lower() == ".flac":
            from mutagen.flac import FLAC

            audio = FLAC(path)
            isrc = audio.get("ISRC", [""])[0]
            rating = audio.get("EXPLICIT", [""])[0]

            explicit = {
                "1": True,
                "0": False
            }.get(rating)

        elif path.suffix.lower() == ".m4a":
            from mutagen.mp4 import MP4

            audio = MP4(path)

            values = audio.get(
                "----:com.apple.iTunes:ISRC", []
            )

            isrc = (
                values[0].decode("utf-8")
                if values else ""
            )

            rating = audio.get("rtng", [None])[0]

            explicit = {
                1: True,
                2: False
            }.get(rating)

        else:
            return False

        if isrc.strip().upper() != expected_isrc.strip().upper():
            return False

        if expected_explicit is True and explicit is False:
            return False

        if expected_explicit is False and explicit is True:
            return False

        return True

    except Exception:
        return False
