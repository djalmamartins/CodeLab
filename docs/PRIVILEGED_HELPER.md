# Privileged Helper

Reserved for the CodeLab privileged helper.

The app UI must not receive unrestricted root access. The helper will expose only narrowly scoped operations such as:

- validate and install Apache virtual-host configuration;
- configure the local `.lab` resolver;
- start/stop/restart approved XAMPP services;
- create backups before changing protected configuration;
- restore the last known-good Apache configuration when validation fails.

Implementation is intentionally deferred from Foundation 0.1.0 so privilege boundaries are designed before writes are enabled.
