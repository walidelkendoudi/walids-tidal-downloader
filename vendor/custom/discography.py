# STEREO_DISCOGRAPHY_V1
from catalog_search import paginate, serialize, is_stereo


def collect_discography(api, album_ids, progress=None):
    from tiddl.core.api.models import Track

    album_ids = list(dict.fromkeys(album_ids))

    tracks = {}
    unavailable = set()
    failed = []
    completed = 0

    for index, resource in enumerate(album_ids, 1):
        if not resource.startswith("album/"):
            raise ValueError("Invalid album resource")

        identifier = resource.split("/", 1)[1]

        if not identifier.isascii() or not identifier.isdigit():
            raise ValueError("Invalid album ID")

        if progress:
            progress(index, len(album_ids))

        try:
            entries = paginate(
                lambda limit, offset: api.get_album_items(
                    album_id=identifier,
                    limit=limit,
                    offset=offset
                )
            )

            for entry in entries:
                item = getattr(entry, "item", entry)

                if not isinstance(item, Track):
                    continue

                if not is_stereo(item):
                    continue

                track = serialize(item, "track")

                if not track["available"]:
                    unavailable.add(track["id"])
                    continue

                tracks.setdefault(track["id"], track)

            completed += 1

        except Exception as exc:
            failed.append({
                "id": resource,
                "error": str(exc)
            })

    return {
        "tracks": list(tracks.values()),
        "albumCount": len(album_ids),
        "completedAlbums": completed,
        "unavailableTracks": len(
            unavailable.difference(tracks)
        ),
        "failedAlbums": failed
    }
