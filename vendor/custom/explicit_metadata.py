from pathlib import Path

EXPLICIT_MARKER = "🅴"


def marked_title(title, explicit):
    if explicit is True:
        title = title.rstrip()
        if not title.endswith(EXPLICIT_MARKER):
            title += " " + EXPLICIT_MARKER
    return title


def apply_explicit_metadata(path, explicit):
    if explicit is not True:
        return

    path = Path(path)

    if path.suffix.lower() == ".flac":
        from mutagen.flac import FLAC

        audio = FLAC(path)
        title = audio.get("TITLE", [""])[0]

        if title:
            audio["TITLE"] = marked_title(title, True)

        audio["EXPLICIT"] = "1"
        audio.save()

    elif path.suffix.lower() == ".m4a":
        from mutagen.mp4 import MP4

        audio = MP4(path)
        title = audio.get("\xa9nam", [""])[0]

        if title:
            audio["\xa9nam"] = [
                marked_title(title, True)
            ]

        audio["rtng"] = [1]
        audio.save()
