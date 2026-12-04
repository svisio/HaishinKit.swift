import Foundation
import libsrt
import Darwin

var failures = 0
var checks = 0
func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    checks += 1
    if !condition() { failures += 1; print("FAIL: \(message)") }
}
func int32(_ data: Data?) -> Int32? {
    guard let data, data.count == 4 else { return nil }
    var value: Int32 = 0
    _ = withUnsafeMutableBytes(of: &value) { data.copyBytes(to: $0) }
    return value
}
func options(_ query: String) -> [SRTSocketOption: Any] {
    SRTSocketOption.from(uri: URL(string: "srt://127.0.0.1:8890?" + query)!)
}

let parsed = options("latency=2000&peerlatency=2000&rcvlatency=2000&streamid=publish:test=one")
for key: SRTSocketOption in [.latency, .peerlatency, .rcvlatency] {
    check(int32(key.data(parsed[key]!)) == 2000, "URL \(key) encodes 2000 ms")
}
check(SRTSocketOption.streamid.data(parsed[.streamid]!) == Data("publish:test=one".utf8), "streamid retains equals")
check(int32(SRTSocketOption.latency.data(2000)) == 2000, "typed Int supported")
for value in ["nope", "2000ms", "1.5", "2147483648", "-2147483649", "999999999999999999999999"] {
    check(SRTSocketOption.latency.data(value) == nil, "reject invalid/overflow Int32 \(value)")
}
check(int32(SRTSocketOption.latency.data("2147483647")) == Int32.max, "Int32 upper boundary")
check(int32(SRTSocketOption.latency.data("-2147483648")) == Int32.min, "Int32 lower boundary")

check(srt_startup() == 0, "libsrt startup")
let socket = srt_create_socket()
check(socket != SRT_INVALID_SOCK, "create real libsrt socket")
check(SRTSocketOption.configure(socket, binding: .pre, options: options("latency=2000")).isEmpty, "apply URL latency to socket")
for key: SRTSocketOption in [.peerlatency, .rcvlatency] {
    var value: Int32 = -1
    var size = Int32(MemoryLayout<Int32>.size)
    check(srt_getsockopt(socket, 0, key.symbol, &value, &size) == 0, "read socket \(key)")
    check(value == 2000, "socket \(key) actually 2000 ms (got \(value))")
}
// A successfully parsed URL must change the real 64-bit socket option.
for (text, expected) in [("0", Int64(0)), ("4294967296", Int64(4_294_967_296)), ("-1", Int64(-1))] {
    check(SRTSocketOption.configure(socket, binding: .pre, options: options("maxbw=" + text)).isEmpty, "apply maxbw=" + text)
    var actual: Int64 = -2
    var size = Int32(MemoryLayout<Int64>.size)
    check(srt_getsockopt(socket, 0, SRTO_MAXBW, &actual, &size) == 0 && actual == expected, "socket maxbw=" + text)
}
for text in ["1.5", "9223372036854775808", "invalid"] {
    check(SRTSocketOption.maxbw.data(text) == nil, "reject invalid Int64 " + text)
}
check(SRTSocketOption.maxbw.data(Int64(0)) != nil, "typed Int64 supported")
check(SRTSocketOption.configure(socket, binding: .pre, options: options("latency=bogus")) == ["latency"], "invalid URL latency reported as configuration failure")
check(SRTSocketOption.configure(socket, binding: .pre, options: options("latency=-1")) == ["latency"], "libsrt rejects negative latency")
check(SRTSocketOption.configure(socket, binding: .pre, options: options("streamid=publish:test=one")).isEmpty, "apply stream ID unchanged")
var streamID = [CChar](repeating: 0, count: 512)
var streamIDSize = Int32(streamID.count)
check(srt_getsockopt(socket, 0, SRTO_STREAMID, &streamID, &streamIDSize) == 0, "read socket stream ID")
check(String(cString: streamID) == "publish:test=one", "socket stream ID unchanged")
_ = srt_close(socket)

// Real local handshake: the receiver retains its default latency, while the
// caller requests 2000 ms through the same URL/configure path as SRTConnection.
let listener = srt_create_socket()
let caller = srt_create_socket()
check(SRTSocketOption.rcvsyn.setOption(listener, value: false), "nonblocking local accept")
var address = sockaddr_in()
address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
address.sin_family = sa_family_t(AF_INET)
address.sin_addr.s_addr = inet_addr("127.0.0.1")
var addressSize = Int32(MemoryLayout<sockaddr_in>.size)
let bound = withUnsafePointer(to: &address) {
    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { srt_bind(listener, $0, addressSize) }
}
check(bound == 0, "bind loopback listener on ephemeral port: \(String(cString: srt_getlasterror_str()))")
check(srt_listen(listener, 1) == 0, "listen locally")
let named = withUnsafeMutablePointer(to: &address) {
    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { srt_getsockname(listener, $0, &addressSize) }
}
check(named == 0, "discover loopback port")
check(SRTSocketOption.conntimeo.setOption(caller, value: 1000), "bound local connect timeout")
check(SRTSocketOption.configure(caller, binding: .pre, options: options("latency=2000&streamid=publish:test=one")).isEmpty, "configure caller from URL")
let connected = withUnsafePointer(to: &address) {
    $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { srt_connect(caller, $0, addressSize) }
}
check(connected == 0, "connect real local SRT caller")
if connected == 0 {
    let accepted = srt_accept(listener, nil, nil)
    check(accepted != SRT_INVALID_SOCK, "accept real local SRT caller")
    var stats = SRT_TRACEBSTATS()
    check(srt_bstats(caller, &stats, 0) == 0, "read negotiated caller stats")
    check(stats.msSndTsbPdDelay == 2000, "negotiated sender delivery delay is 2000 ms (got \(stats.msSndTsbPdDelay))")
    print("NEGOTIATED peerDelayMs=\(stats.msSndTsbPdDelay)")
    if accepted != SRT_INVALID_SOCK { _ = srt_close(accepted) }
}
_ = srt_close(caller)
_ = srt_close(listener)
_ = srt_cleanup()

// Old code traps on these instead of rejecting them; run after baseline-safe cases.
if failures == 0 {
    check(SRTSocketOption.latency.data(Int.max) == nil, "typed Int overflow rejected without trap")
    check(SRTSocketOption.latency.data(Int.min) == nil, "typed Int underflow rejected without trap")
}
print("RESULT checks=\(checks) failures=\(failures)")
exit(failures == 0 ? 0 : 1)
