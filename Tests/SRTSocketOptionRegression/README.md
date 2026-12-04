# SRT latency regression

On macOS, run `bash tools/test-srt-socket-options.sh` from the repository root. The test compiles the socket-option encoder against the bundled libsrt, then connects a caller to a listener on an ephemeral loopback UDP port.

It verifies that a URL requesting 2,000 ms of latency negotiates a 2,000 ms peer delivery delay, and checks integer boundaries, invalid option handling, and stream IDs containing an equals sign.

To compare a previous revision, pass the path to its SRTSocketOption.swift as the script's only argument.
