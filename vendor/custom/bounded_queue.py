import asyncio


async def run_queue(items, handler, workers=2, on_result=None):
    if workers < 1:
        raise ValueError("workers must be positive")

    iterator = iter(items)
    stats = {"completed": 0, "failed": 0}

    async def worker():
        while True:
            try:
                item = next(iterator)
            except StopIteration:
                return

            try:
                await handler(item)
            except asyncio.CancelledError:
                raise
            except Exception as exc:
                stats["failed"] += 1
                if on_result:
                    on_result(item, False, str(exc))
            else:
                stats["completed"] += 1
                if on_result:
                    on_result(item, True, None)

    async with asyncio.TaskGroup() as group:
        for _ in range(workers):
            group.create_task(worker())

    return stats
