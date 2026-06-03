#!/usr/bin/env python3

import argparse
import socket
import struct
import sys


AUTH = 3
COMMAND = 2


def packet(request_id, packet_type, payload):
    data = payload.encode("utf-8") + b"\x00\x00"
    length = 8 + len(data)
    return struct.pack("<iii", length, request_id, packet_type) + data


def read_packet(sock):
    header = sock.recv(4)
    if len(header) != 4:
      raise RuntimeError("short rcon packet header")

    (length,) = struct.unpack("<i", header)
    body = b""
    while len(body) < length:
        chunk = sock.recv(length - len(body))
        if not chunk:
            raise RuntimeError("short rcon packet body")
        body += chunk

    request_id, packet_type = struct.unpack("<ii", body[:8])
    payload = body[8:-2].decode("utf-8", errors="replace")
    return request_id, packet_type, payload


def main():
    parser = argparse.ArgumentParser(description="Minimal Minecraft RCON client")
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, required=True)
    parser.add_argument("--password", required=True)
    parser.add_argument("command", nargs=argparse.REMAINDER)
    args = parser.parse_args()

    if not args.command:
        print("error: missing rcon command", file=sys.stderr)
        return 2

    command = " ".join(args.command)

    with socket.create_connection((args.host, args.port), timeout=10) as sock:
        sock.sendall(packet(1, AUTH, args.password))
        auth_id, _, _ = read_packet(sock)
        if auth_id == -1:
            print("error: rcon authentication failed", file=sys.stderr)
            return 1

        sock.sendall(packet(2, COMMAND, command))
        _, _, output = read_packet(sock)
        if output:
            print(output, end="" if output.endswith("\n") else "\n")

    return 0


if __name__ == "__main__":
    sys.exit(main())
