# Code Signing Policy

**Where it stands:** Periscope has applied to the SignPath Foundation, which
signs open source programs for free. Until it's accepted, the Windows files
aren't signed, and [Windows warns about
them](troubleshooting.md#windows-and-antivirus-warnings). This page is the
policy signed files will follow, and will say when the first ones are out.

Free code signing provided by [SignPath.io](https://about.signpath.io/),
certificate by [SignPath Foundation](https://signpath.org/).

## What Is Signed

Only Windows programs built from Periscope's own source code, in its [public
repository](https://github.com/TraceApps/periscope): the app, its installer
and Periscope Agent. A signed file names **SignPath Foundation** as its
publisher. Files that come from other projects keep whatever signature their
own makers gave them.

Signed files are built by GitHub Actions, on GitHub's own machines, from the
commit the release is tagged with.

The Android app isn't part of this: it's signed with TraceApps' own key.

## Who Does What

Periscope is maintained by one person.

- **Author, reviewer and approver:**
  [thebigjoe1](https://github.com/thebigjoe1)
- **Changes from anyone else** come in as pull requests, and are reviewed
  before they're merged.
- **Each release** is approved for signing by hand.

## Privacy

Periscope has no telemetry, no analytics and no crash reporting. It sends
nothing to other systems except what you or the person who set it up ask for
(the computers and servers you connect to), and a few services needed for
connections and updates. [What Periscope Contacts Outside Your
Server](security.md#what-periscope-contacts-outside-your-server) lists each
one, what it sees and how to turn it off.

## Checking a File or Reporting One

Every release has checksums: see [Checking a
download](install.md#checking-a-download).

If a file claims to be Periscope and looks wrong, or a signed one does
something it shouldn't, [report it
privately](https://github.com/TraceApps/periscope/security/policy). A file
signed by SignPath Foundation can also be reported to them, at
`support@signpath.io`.
