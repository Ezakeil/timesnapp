Project structure notes.

Folders:
- lib/domain: Domain layer
- lib/data: Data sources and repositories
- lib/presentation: UI widgets and screens
- lib/src/core: Core platform services and utilities
- lib/src/services: External protocol stubs (NTP, time zone, etc.)

Next: implement a robust NTP TrueTime engine in lib/src/core/true_time.dart and
wire it into the app's startup sequence.