#if os(Windows)
import ucrt
import WinSDK

@discardableResult
func setenv(_ name: String, _ value: String, _ overwrite: Int32) -> Int32 { _putenv_s(name, value) }

func getuid() -> UInt32 { 1000 }

func usleep(_ microseconds: UInt32) { Sleep(max(1, microseconds / 1000)) }

func pthread_self() -> UInt32 { GetCurrentThreadId() }

func getppid() -> Int32 {
    let snapshot = CreateToolhelp32Snapshot(DWORD(TH32CS_SNAPPROCESS), 0)
    defer { CloseHandle(snapshot) }
    let own = GetCurrentProcessId()
    var entry = PROCESSENTRY32W()
    entry.dwSize = DWORD(MemoryLayout<PROCESSENTRY32W>.size)
    var found = Process32FirstW(snapshot, &entry)
    while found, entry.th32ProcessID != own { found = Process32NextW(snapshot, &entry) }
    return found ? Int32(bitPattern: entry.th32ParentProcessID) : 0
}
#endif
