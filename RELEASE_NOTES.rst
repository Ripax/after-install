After Install
=============

v1.1.1
------
* Fixed an issue with offline restore on certain Btrfs layouts.
* Release 1.1.1 fresh install tested.

v1.1.0
------
* Added pre-install system backups with read-only Btrfs snapshots and a
	separate boot copy for supported system layouts.
* Added an offline restore workflow with a dry run, recovery logs, and retained
	copies of the original system and boot files.
* Improved file deployment with previews, collision backups, and an installation
	report.

Desktop and tools
~~~~~~~~~~~~~~~~~

* Updated the lock screen and Quickshell shortcuts.
* Updated web-app installation and removal.

.. important::

	 Offline restore has only been tested with mocks, not on a real Btrfs/EFI
	 recovery. Keep an independent backup and test recovery on a disposable
	 machine. See the README for supported layouts and detailed limitations.

v1.0.0
------
* Initial release.