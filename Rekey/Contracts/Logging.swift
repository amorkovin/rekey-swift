import os

extension Logger {
    /// A logger in Rekey's subsystem. Log plain messages only — never API keys, request headers or
    /// URLs that carry keys (CLAUDE.md).
    static func rekey(_ category: String) -> Logger {
        Logger(subsystem: "com.andreymorkovin.rekey.swift", category: category)
    }
}
