import json
import sys
from rich.console import Console
from tiddl.cli.ctx import ContextObject


def artwork(uid):
    if not uid:
        return None

    return (
        "https://resources.tidal.com/images/"
        + uid.replace("-", "/")
        + "/320x320.jpg"
    )


def artist_names(item):
    artists = getattr(item, "artists", None) or []

    if artists:
        return ", ".join(a.name for a in artists)

    artist = getattr(item, "artist", None)

    return getattr(artist, "name", "") or ""


# STEREO_ONLY_V1

def is_stereo(item):
    modes = getattr(item, "audioModes", None) or []
    return "STEREO" in modes


def serialize(item, kind):
    album = getattr(item, "album", None)

    if kind == "track":
        cover = getattr(album, "cover", None)
    elif kind == "artist":
        cover = getattr(item, "picture", None)
    elif kind == "playlist":
        cover = (
            getattr(item, "squareImage", None)
            or getattr(item, "image", None)
        )
    else:
        cover = getattr(item, "cover", None)

    identifier = (
        item.uuid if kind == "playlist"
        else item.id
    )

    title = (
        item.name if kind == "artist"
        else item.title
    )

    media = getattr(item, "mediaMetadata", None)

    return {
        "id": f"{kind}/{identifier}",
        "type": kind,
        "title": title,
        "artist": artist_names(item),
        "album": getattr(album, "title", None),
        "version": getattr(item, "version", None),
        "duration": getattr(item, "duration", None),
        "explicit": getattr(item, "explicit", False) is True,
        "artwork": artwork(cover),
        "quality": getattr(item, "audioQuality", None),
        "qualityTags": getattr(media, "tags", None) or [],
        "trackCount": getattr(item, "numberOfTracks", None),
        "releaseDate": getattr(item, "releaseDate", None),
        "available": getattr(item, "allowStreaming", True)
    }


def search(query):
    ctx = ContextObject(
        api_omit_cache=True,
        debug_path=None,
        console=Console(stderr=True)
    )

    result = ctx.api.get_search(query=query)

    output = {}

    for kind in ["track", "album", "artist", "playlist"]:
        group = getattr(result, kind + "s")

        output[kind + "s"] = [
            serialize(item, kind)
            for item in group.items
            if kind != "track" or is_stereo(item)
        ]

    return output


# COLLECTION_BROWSING_V1

def paginate(fetch):
    offset = 0
    limit = 50
    output = []

    while True:
        page = fetch(limit, offset)
        entries = page.items

        if not entries:
            break

        output.extend(entries)
        offset += len(entries)

        total = getattr(page, "totalNumberOfItems", None)

        if total is not None and offset >= total:
            break

        if total is None and len(entries) < limit:
            break

        if offset >= 10000:
            raise RuntimeError("Collection exceeds browsing limit")

    return output


def browse(resource):
    from tiddl.core.api.models import Track

    kind, identifier = resource.split("/", 1)

    ctx = ContextObject(
        api_omit_cache=True,
        debug_path=None,
        console=Console(stderr=True)
    )

    api = ctx.api

    if kind == "album":
        parent = api.get_album(album_id=identifier)

        entries = paginate(
            lambda limit, offset: api.get_album_items(
                album_id=identifier,
                limit=limit,
                offset=offset
            )
        )

    elif kind == "playlist":
        parent = api.get_playlist(playlist_uuid=identifier)

        entries = paginate(
            lambda limit, offset: api.get_playlist_items(
                playlist_uuid=identifier,
                limit=limit,
                offset=offset
            )
        )

    elif kind == "artist":
        # ARTIST_MODEL_COMPATIBILITY_V1
        from pydantic import ValidationError
        from types import SimpleNamespace

        try:
            parent = api.get_artist(
                artist_id=identifier
            )

        except ValidationError as exc:
            errors = exc.errors()

            if not all(
                error["loc"] == ("type",)
                and error["type"] == "missing"
                for error in errors
            ):
                raise

            data = errors[0].get("input")

            if not isinstance(data, dict):
                raise

            if str(data.get("id")) != identifier:
                raise

            if not data.get("name"):
                raise

            parent = SimpleNamespace(**data)


        albums = []

        for category in ["ALBUMS", "EPSANDSINGLES"]:
            entries = paginate(
                lambda limit, offset: api.get_artist_albums(
                    artist_id=identifier,
                    limit=limit,
                    offset=offset,
                    filter=category
                )
            )

            albums.extend(
                serialize(item, "album")
                for item in entries
            )

        unique = {
            item["id"]: item for item in albums
        }

        return {
            "parent": serialize(parent, kind),
            "tracks": [],
            "albums": list(unique.values())
        }

    else:
        raise ValueError("Unsupported collection type")

    tracks = []

    for entry in entries:
        item = getattr(entry, "item", entry)

        if isinstance(item, Track) or (
            hasattr(item, "trackNumber")
            and hasattr(item, "audioQuality")
        ):
            if is_stereo(item):
                tracks.append(serialize(item, "track"))

    return {
        "parent": serialize(parent, kind),
        "tracks": tracks,
        "albums": []
    }


# DISCOGRAPHY_COMMAND_V1

def prepare_discography(resource):
    from discography import collect_discography

    if not resource.startswith("artist/"):
        raise ValueError("Expected an artist resource")

    identifier = resource.split("/", 1)[1]

    if not identifier.isascii() or not identifier.isdigit():
        raise ValueError("Invalid artist ID")

    collection = browse(resource)

    album_ids = [
        album["id"]
        for album in collection["albums"]
    ]

    ctx = ContextObject(
        api_omit_cache=True,
        debug_path=None,
        console=Console(stderr=True)
    )

    def progress(current, total):
        print(
            f"Preparing release {current}/{total}",
            file=sys.stderr,
            flush=True
        )

    result = collect_discography(
        ctx.api,
        album_ids,
        progress=progress
    )

    result["artist"] = collection["parent"]

    return result


if __name__ == "__main__":
    try:
        query = sys.argv[1].strip()

        if not query:
            raise ValueError("Search query is empty")

        if query.startswith("discography:"):
            result = prepare_discography(
                query.removeprefix("discography:")
            )
        elif query.startswith("browse:"):
            result = browse(
                query.removeprefix("browse:")
            )
        else:
            result = search(query)

        print(json.dumps(
            result,
            ensure_ascii=False,
            default=str
        ))

    except Exception as exc:
        print(str(exc), file=sys.stderr)
        sys.exit(1)
