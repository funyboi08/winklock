import AppKit

// Writing to a scanner that has just quit must be an error, not a crash.
signal(SIGPIPE, SIG_IGN)

// One binary, three roles. See docs/PLAN.md.
switch CommandLine.arguments.dropFirst().first {
case "--scan": Scanner.run()
case "--settings": SettingsApp.run()
default: Agent.run()
}
