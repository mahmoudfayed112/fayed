#!/usr/bin/env python3
"""
parse_btsnoop.py — extract the BLE/ATT commands from an Android
`btsnoop_hci.log` capture, with no third-party dependencies.

Use this to discover the ROX01 protocol: capture the OFFICIAL app driving the
car (Developer options -> Enable Bluetooth HCI snoop log), pull the log, and
run this parser. It prints every ATT write / read / notification with its
handle and payload bytes, then a grouped summary of unique (operation, handle,
payload) tuples — which is exactly the command set you need to replicate in
`lib/features/control/rox_protocol.dart` and the handles for
`lib/core/ble/ble_constants.dart`.

Usage:
    python3 parse_btsnoop.py btsnoop_hci.log
    python3 parse_btsnoop.py btsnoop_hci.log --writes-only
    python3 parse_btsnoop.py btsnoop_hci.log --handle 0x0012

btsnoop format reference: http://www.fte.com/webhelp/bpa600/Content/Technical_Information/BT_Snoop_File_Format.htm
"""

import argparse
import struct
import sys
from collections import OrderedDict

# ATT opcodes we care about (BLE core spec, Vol 3 Part F).
ATT_OPCODES = {
    0x01: "ERROR_RSP",
    0x02: "EXCHANGE_MTU_REQ",
    0x03: "EXCHANGE_MTU_RSP",
    0x04: "FIND_INFO_REQ",
    0x05: "FIND_INFO_RSP",
    0x08: "READ_BY_TYPE_REQ",
    0x09: "READ_BY_TYPE_RSP",
    0x0A: "READ_REQ",
    0x0B: "READ_RSP",
    0x0C: "READ_BLOB_REQ",
    0x0D: "READ_BLOB_RSP",
    0x10: "READ_BY_GROUP_TYPE_REQ",
    0x11: "READ_BY_GROUP_TYPE_RSP",
    0x12: "WRITE_REQ",
    0x13: "WRITE_RSP",
    0x16: "PREPARE_WRITE_REQ",
    0x17: "PREPARE_WRITE_RSP",
    0x18: "EXECUTE_WRITE_REQ",
    0x19: "EXECUTE_WRITE_RSP",
    0x1B: "NOTIFICATION",
    0x1D: "INDICATION",
    0x1E: "CONFIRMATION",
    0x52: "WRITE_CMD",
    0x16: "PREPARE_WRITE_REQ",
    0xD2: "SIGNED_WRITE_CMD",
}

# Operations that carry handle + value (the interesting ones for commands).
HANDLE_VALUE_OPS = {0x12, 0x52, 0x1B, 0x1D, 0xD2, 0x0B}

L2CAP_CID_ATT = 0x0004

BTSNOOP_MAGIC = b"btsnoop\x00"


def hexstr(data: bytes) -> str:
    return " ".join(f"{b:02x}" for b in data)


def ascii_preview(data: bytes) -> str:
    return "".join(chr(b) if 32 <= b < 127 else "." for b in data)


class AclReassembler:
    """Reassembles L2CAP PDUs from (possibly fragmented) HCI ACL packets."""

    def __init__(self):
        # acl_handle -> dict(remaining=int, buf=bytearray)
        self._pending = {}

    def feed(self, acl_handle, pb_flag, acl_payload):
        """Yields complete L2CAP PDUs (bytes) as they finish."""
        results = []
        if pb_flag in (0b00, 0b10):
            # First (or complete) fragment of a new L2CAP PDU.
            if len(acl_payload) < 4:
                return results
            l2cap_len = struct.unpack_from("<H", acl_payload, 0)[0]
            total = l2cap_len + 4  # + 4 for L2CAP header (len + cid)
            buf = bytearray(acl_payload)
            if len(buf) >= total:
                results.append(bytes(buf[:total]))
                self._pending.pop(acl_handle, None)
            else:
                self._pending[acl_handle] = {
                    "remaining": total - len(buf),
                    "buf": buf,
                }
        else:
            # Continuation fragment.
            p = self._pending.get(acl_handle)
            if p is None:
                return results
            take = min(p["remaining"], len(acl_payload))
            p["buf"].extend(acl_payload[:take])
            p["remaining"] -= take
            if p["remaining"] <= 0:
                results.append(bytes(p["buf"]))
                self._pending.pop(acl_handle, None)
        return results


def parse_att(l2cap_pdu):
    """Given a complete L2CAP PDU, return an ATT record dict or None."""
    if len(l2cap_pdu) < 4:
        return None
    length, cid = struct.unpack_from("<HH", l2cap_pdu, 0)
    if cid != L2CAP_CID_ATT:
        return None
    att = l2cap_pdu[4 : 4 + length]
    if not att:
        return None
    opcode = att[0]
    name = ATT_OPCODES.get(opcode, f"UNKNOWN_0x{opcode:02x}")
    rec = {"opcode": opcode, "op_name": name, "handle": None, "value": b""}
    if opcode in HANDLE_VALUE_OPS and len(att) >= 3:
        rec["handle"] = struct.unpack_from("<H", att, 1)[0]
        rec["value"] = att[3:]
    else:
        rec["value"] = att[1:]
    return rec


def iter_btsnoop(path):
    """Yields (ts_us, direction_recv, h4_type, packet_bytes) per record."""
    with open(path, "rb") as f:
        header = f.read(16)
        if len(header) < 16 or header[:8] != BTSNOOP_MAGIC:
            raise ValueError(
                "Not a btsnoop file (bad magic). Is this really btsnoop_hci.log?"
            )
        _version, datalink = struct.unpack_from(">II", header, 8)
        # Android uses datalink 1002 (H4: each packet prefixed by a type byte).
        while True:
            rec_hdr = f.read(24)
            if len(rec_hdr) < 24:
                break
            orig_len, incl_len, flags, _drops, ts = struct.unpack(
                ">IIIIq", rec_hdr
            )
            data = f.read(incl_len)
            if len(data) < incl_len:
                break
            direction_recv = bool(flags & 0x01)
            if datalink == 1002:
                if not data:
                    continue
                h4_type = data[0]
                packet = data[1:]
            else:
                # Fallback: assume first byte is H4 type anyway.
                h4_type = data[0] if data else 0
                packet = data[1:]
            yield ts, direction_recv, h4_type, packet


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("logfile", help="path to btsnoop_hci.log")
    ap.add_argument("--writes-only", action="store_true",
                    help="only show writes from the phone to the device")
    ap.add_argument("--handle", default=None,
                    help="filter to a single ATT handle, e.g. 0x0012")
    ap.add_argument("--no-stream", action="store_true",
                    help="skip the per-packet stream, print only the summary")
    args = ap.parse_args()

    want_handle = int(args.handle, 16) if args.handle else None
    reasm = AclReassembler()
    # summary: (op_name, handle, value_hex) -> count
    summary = OrderedDict()
    n_att = 0

    try:
        records = list(iter_btsnoop(args.logfile))
    except (ValueError, FileNotFoundError) as e:
        print(f"ERROR: {e}", file=sys.stderr)
        return 2

    if not args.no_stream:
        print("=== ATT packet stream (phone<->device) ===")
    for ts, recv, h4_type, packet in records:
        if h4_type != 0x02:  # only ACL data carries ATT
            continue
        if len(packet) < 4:
            continue
        handle_flags, _dlen = struct.unpack_from("<HH", packet, 0)
        acl_handle = handle_flags & 0x0FFF
        pb_flag = (handle_flags >> 12) & 0x03
        acl_payload = packet[4:]
        for pdu in reasm.feed(acl_handle, pb_flag, acl_payload):
            rec = parse_att(pdu)
            if rec is None:
                continue
            n_att += 1
            is_write = rec["opcode"] in (0x12, 0x52, 0xD2)
            if args.writes_only and not is_write:
                continue
            if want_handle is not None and rec["handle"] != want_handle:
                continue
            arrow = "RECV<-dev" if recv else "SEND->dev"
            hs = f"0x{rec['handle']:04x}" if rec["handle"] is not None else "  -   "
            val = rec["value"]
            if not args.no_stream:
                print(f"[{ts:>16}] {arrow} {rec['op_name']:<22} "
                      f"handle={hs}  {hexstr(val)}   \"{ascii_preview(val)}\"")
            if rec["handle"] is not None:
                key = (rec["op_name"], rec["handle"], hexstr(val))
                summary[key] = summary.get(key, 0) + 1

    print()
    print("=== SUMMARY: unique (operation, handle, payload) ===")
    print(f"(total ATT PDUs parsed: {n_att})")
    if not summary:
        print("No ATT writes/notifications with handles were found.")
        print("Tips: confirm the capture covers the moment you operated the car,")
        print("and that it is the Android btsnoop_hci.log (datalink 1002).")
    else:
        print(f"{'count':>5}  {'operation':<22} {'handle':<8} payload")
        print("-" * 72)
        for (op, handle, vh), count in sorted(
            summary.items(), key=lambda kv: (-kv[1], kv[0][0])
        ):
            print(f"{count:>5}  {op:<22} 0x{handle:04x}  {vh}")
    print()
    print("Next: map the writes you triggered (e.g. pressing 'unlock' in the")
    print("official app) to their bytes, then encode them in rox_protocol.dart;")
    print("put the write handle's characteristic UUID in ble_constants.dart.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
