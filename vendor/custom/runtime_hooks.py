from functools import wraps

from explicit_metadata import (
    marked_title,
    apply_explicit_metadata,
)


def install_hooks():
    import tiddl.core.utils.format as formatter
    import tiddl.core.metadata as metadata
    import tiddl.core.metadata.track as track_metadata
    import tiddl.cli.commands.download as download_module

    if getattr(formatter, "_walids_hooks_installed", False):
        return

    original_generate = formatter.generate_template_data
    original_metadata = track_metadata.add_track_metadata

    @wraps(original_generate)
    def generate(*args, **kwargs):
        data = original_generate(*args, **kwargs)
        item = data.get("item")

        if item is not None:
            explicit = getattr(item.explicit, "value", None)

            item.title = marked_title(
                item.title, explicit
            )

            item.title_version = marked_title(
                item.title_version, explicit
            )

            if not item.artist:
                item.artist = (
                    item.artists
                    or item.artists_with_features
                )

        return data

    @wraps(original_metadata)
    def write_metadata(path, track, *args, **kwargs):
        result = original_metadata(
            path, track, *args, **kwargs
        )

        apply_explicit_metadata(
            path,
            getattr(track, "explicit", None)
        )

        return result

    formatter.generate_template_data = generate

    track_metadata.add_track_metadata = write_metadata
    metadata.add_track_metadata = write_metadata
    download_module.add_track_metadata = write_metadata

    # LEGACY_DUPLICATE_PROTECTION_V1
    from pathlib import Path
    from duplicate_detection import matches_existing_track
    from tiddl.core.api.models import Track
    from tiddl.cli.commands.download.downloader import Downloader
    from tiddl.cli.utils.download import get_existing_track_filename

    original_download = Downloader.download

    @wraps(original_download)
    async def download(self, item, file_path):
        if (
            isinstance(item, Track)
            and item.allowStreaming
            and self.skip_existing
            and getattr(item, "explicit", None) is True
        ):
            filename = get_existing_track_filename(
                item.audioQuality,
                self.track_quality,
                file_path
            )

            current = self.get_path(
                self.scan_path, filename
            )

            if (
                not current.exists()
                and filename.stem.endswith(" 🅴")
            ):
                legacy = filename.with_name(
                    filename.stem.removesuffix(" 🅴")
                    + filename.suffix
                )

                existing = self.get_path(
                    self.scan_path, legacy
                )

                if matches_existing_track(existing, item):
                    self.rich_output.show_item_result(
                        result_message="[yellow]Exists",
                        item_description=item.title,
                        item_path=existing
                    )

                    return existing, False

        return await original_download(
            self, item, file_path
        )

    Downloader.download = download


    # LIVE_QUEUE_EVENTS_V1
    import json

    original_queue_download = Downloader.download

    def emit_queue_event(item, status, path=None, error=None):
        payload = {
            "resource": f"track/{item.id}",
            "title": item.title,
            "status": status,
            "path": str(path) if path else None,
            "error": str(error) if error else None
        }
        print(
            "\nWALID_TASK:" + json.dumps(payload, separators=(",", ":")) + "\n",
            flush=True
        )

    @wraps(original_queue_download)
    async def queue_download(self, item, file_path):
        emit_queue_event(item, "downloading")
        try:
            path, downloaded = await original_queue_download(
                self, item, file_path
            )
            if path is not None and Path(path).is_file():
                emit_queue_event(item, "completed", path=path)
            else:
                emit_queue_event(
                    item, "failed",
                    error="No completed output file was produced."
                )
            return path, downloaded
        except Exception as exc:
            emit_queue_event(item, "failed", error=exc)
            raise

    Downloader.download = queue_download

    # LIVE_DOWNLOAD_SPEED_V1
    import time
    from tiddl.cli.commands.download.output import RichOutput

    original_advance = RichOutput.download_advance

    @wraps(original_advance)
    def speed_advance(self, task_id, size):
        now = time.monotonic()

        if not hasattr(self, "_speed_time"):
            self._speed_time = now
            self._speed_bytes = 0

        self._speed_bytes += max(0, size)
        elapsed = now - self._speed_time

        if elapsed >= 0.5:
            print(
                f"\nWALID_SPEED:{int(self._speed_bytes / elapsed)}\n",
                flush=True
            )
            self._speed_time = now
            self._speed_bytes = 0

        return original_advance(self, task_id, size)

    RichOutput.download_advance = speed_advance
    formatter._walids_hooks_installed = True
