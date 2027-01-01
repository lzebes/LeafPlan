# LeafPlan

Plan your day, study with eye breaks, and lock the apps and websites that distract you. For macOS.

<p align="center"><img src="docs/plan.png" width="760" alt="A week of color-coded tasks"></p>

| Study | Locked |
| --- | --- |
| <img src="docs/study.png" alt="Study timer shown as a leaf"> | <img src="docs/locked.png" alt="Locked apps and websites with their logos"> |

- **Plan.** Click or drag on the calendar to add a task, drag it to move it, drag its bottom edge to change its length.
  Give each type of task its own color, repeat tasks on any weekdays, and get a reminder before they start.
  When a task starts, LeafPlan offers to lock your distractions until it ends.
- **Study.** Choose how long to study and how long to rest your eyes. A notification and then a countdown window
  appear when it is time for a break. Turn on Repeat to keep going round until you end it.
- **Block.** Lock apps and websites for a set time. The lock survives quitting the app and restarting the Mac.
  The only way out early is typing a long random passage (10,000 words by default).

## Build and run

    ./build.sh
    open build/LeafPlan.app

Needs an Apple silicon Mac with macOS 13 or later and the Xcode Command Line Tools. Drag `build/LeafPlan.app` to
`/Applications` to keep it.

Locking needs a background helper. Click **Install** on the Block screen and enter your administrator password once.
If you used this app when it was called Holdfast, installing the helper replaces the old one and carries over a running
lock. Your lists carry over too. You can then delete `Holdfast.app`.

## How it works

- `Sources/App` is the SwiftUI app. It stays in the menu bar when its window is closed, so breaks and lock prompts keep
  working. Task reminders are scheduled with macOS up to two weeks ahead and arrive even if LeafPlan has quit.
- `Sources/Enforcer` is the helper that macOS starts at boot and restarts if it is killed. While a lock is active it
  closes locked apps as soon as they open (matched by bundle identifier, so renaming or moving an app does not help) and
  redirects locked sites to nowhere in `/etc/hosts`, rewriting the entries if they are removed.
- The lock countdown ignores changes to the system date and time.
- A running lock can only be made stricter: you can add time, apps and websites, but never remove them.
- Website logos are downloaded from each site itself when you add it, and kept in
  `~/Library/Application Support/LeafPlan` with your plan.

## Limits

- Website locking works by hostname. Restart your browser after starting a lock so open tabs and cached connections drop.
  iCloud Private Relay and VPN browser extensions can bypass it.
- Someone with the administrator password and a terminal can still remove the helper by hand. LeafPlan makes that
  inconvenient, not impossible.

## Remove

With no lock active, open Settings (the gear) and choose **Remove lock helper…**. Logs are in `/Library/Logs/LeafPlan.log`.
