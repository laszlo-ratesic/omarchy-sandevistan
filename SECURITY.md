# Security

## Reporting a vulnerability

Please **don't** open a public issue. Use GitHub's private vulnerability reporting
(*Security → Report a vulnerability* on this repository). You'll get a reply within
a week.

## Privilege model

- **Everything runs as your user.** That covers the installer, `sdvctl`, the `sdvd`
  daemon (a user unit) and the shell plugin. The daemon unit deliberately does not set
  `NoNewPrivileges`: Omarchy's own theme switch elevates through pkexec for its browser
  and boot-splash steps, and must keep working when a switch is automatic.
- **The only root operation is the optional `sdvctl setup-gpu` / `remove-gpu`.**
  - It works only from a terminal.
  - It prints the script and asks for confirmation.
  - It then feeds those exact bytes to `sudo bash -s`, so the file can't change
    between review and execution.
- **What that setup grants:** the udev rule makes one sysfs attribute (`power/control`
  of the discrete GPU) writable by the `wheel` group. Any process running as a wheel
  user can then set that GPU's runtime-PM policy to `on` or `auto` without a password.
  Nothing else is granted, and no services are installed.
- **Untrusted text:** process names (from `/proc`) and configured mode names reach the
  HUD and the bar. Both render them as plain text only.
- **No network access:** the program makes no network requests at run time.
