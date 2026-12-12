import asyncio, ipaddress
from transport import Rejected


class Remote:
    def __init__(self):
        self.pending = None
        self.address = None

    async def command(self, action, host, pin, storage):
        import pyatv
        from pyatv.const import Protocol

        loop = asyncio.get_running_loop()
        address = ipaddress.ip_address(host)
        if not address.is_private or address.is_loopback or address.is_link_local:
            raise Rejected("TV LAN IP required")
        async with asyncio.timeout(18):
            if action == "finish":
                if not self.pending or host != self.address:
                    raise Rejected("Begin pairing first")
                handler = self.pending
                self.pending = None
                try:
                    handler.pin(int(pin))
                    await handler.finish()
                    if not handler.has_paired:
                        raise Rejected("Pairing failed")
                    storage["remote"] = [host, handler.service.credentials]
                    return "Paired"
                finally:
                    await handler.close()
            devices = await pyatv.scan(loop, hosts=[str(address)], timeout=4)
            if not devices:
                raise Rejected("TV unavailable")
            tv = devices[0]
            if action == "pair":
                if self.pending:
                    await self.pending.close()
                self.pending = await pyatv.pair(tv, Protocol.Companion, loop)
                self.address = host
                await self.pending.begin()
                return "Enter the PIN shown on Apple TV"
            ip, credentials = storage.get("remote", [None, None])
            if ip != host or not credentials:
                raise Rejected("Pair this TV first")
            tv.set_credentials(Protocol.Companion, credentials)
            device = await pyatv.connect(tv, loop)
            try:
                if action == "launch":
                    apps = await device.apps.app_list()
                    app = next(
                        (
                            a
                            for a in apps
                            if a.name == "SportsDeck"
                            or a.identifier == "tv.sportsdeck.viewer"
                        ),
                        None,
                    )
                    if not app:
                        raise Rejected("Install SportsDeck")
                    await device.apps.launch_app(app.identifier)
                elif action in [
                    "play_pause",
                    "menu",
                    "select",
                    "up",
                    "down",
                    "left",
                    "right",
                ]:
                    await getattr(device.remote_control, action)()
                else:
                    raise Rejected("Unsupported command")
                return "Command sent"
            finally:
                device.close()
