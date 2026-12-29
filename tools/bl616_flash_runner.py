#!/usr/bin/env python3
"""Runs Bouffalo Lab's BL616 flasher (bflb-mcu-tool-uart) with safer USB writes.

Taken from NanoQL's tools/bl616_flash_runner.py, by pR-0000
(https://github.com/pR-0000/NanoQL), with --self-test added. Called by
nanolynx_bl616.py, not by hand.
SPDX-License-Identifier: GPL-3.0-or-later
"""

from __future__ import annotations

import sys

BL616_WRITE_TIMEOUT_SECONDS = 30.0
BL616_FLASH_PAYLOAD_SIZE = 256


def main() -> None:
    # Importing the package adds its internal "libs" directory to sys.path.
    # bflb-mcu-tool 1.10.1 otherwise forces a three-second PySerial write
    # timeout, too short for some BL616 USB links on Windows and macOS.
    import bflb_mcu_tool  # noqa: F401
    from libs import bflb_eflash_loader, bflb_interface_uart

    original_if_init = bflb_interface_uart.BflbUartPort.if_init
    original_flash_load = bflb_eflash_loader.BflbEflashLoader.flash_load_main_process

    def if_init_with_tolerant_writes(self, *args, **kwargs):
        result = original_if_init(self, *args, **kwargs)
        if self._ser is not None:
            self._ser.write_timeout = BL616_WRITE_TIMEOUT_SECONDS
        return result

    def flash_load_without_compression(self, *args, **kwargs):
        # The BL616 USB BootROM can stop consuming the compressed stream on some
        # hosts. Plain flash_write commands are acknowledged one by one.
        self._decompress_write = False
        # Once the image is verified, the loader resets the CPU, which starts it
        # from the Flash: UPDATE has been released, no power cycle is needed.
        self._cpu_reset = True
        # 256-byte blocks instead of 2048 do not fill the BootROM's USB endpoint.
        self._bflb_com_tx_size = BL616_FLASH_PAYLOAD_SIZE + 8
        return original_flash_load(self, *args, **kwargs)

    bflb_interface_uart.BflbUartPort.if_init = if_init_with_tolerant_writes
    bflb_eflash_loader.BflbEflashLoader.flash_load_main_process = flash_load_without_compression

    if sys.argv[1:] == ["--self-test"]:
        print("bflb-mcu-tool-uart: ready")
        return
    # Its exit code is 0 even when it fails: the caller reads the transcript.
    bflb_eflash_loader.run()


if __name__ == "__main__":
    main()
