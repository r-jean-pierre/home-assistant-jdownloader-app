# JDownloader 2 Home Assistant App

[Repository overview](../README.md) · [Guide en français](fr.md)

![JDownloader 2 desktop in Home Assistant through Ingress](../docs/images/jdownloader-home-assistant.webp)

## Install from the Home Assistant Store

1. In Home Assistant, open **Settings → Apps → Install app → Repositories**.
2. Add `https://github.com/r-jean-pierre/home-assistant-jdownloader-app`.
3. Select **JDownloader 2**, then click **Install** and **Start**.
4. From the App page, select **Open Web UI**. Enable **Show in sidebar** for quick access.

Home Assistant opens the desktop through Ingress. The App Store uses a pre-built image from GitHub Container Registry for your platform.

## Choose a download location

| What | Path |
| --- | --- |
| Default download destination in JDownloader | `/output/jdownloader` |
| Matching location on Home Assistant | `/share/jdownloader` |
| Persistent App settings and history | `/config` |

`/output/jdownloader` is the default destination for a new install. Individual packages can use another destination, so check the package settings if a download goes elsewhere.

With no network mount configured at `/share/jdownloader`, downloads sent to `/output/jdownloader` use local Home Assistant share storage. When an SMB or NFS mount is configured there, those downloads use the server only while the share is mounted and available. A network interruption can cause download errors without switching JDownloader to local storage.

### Use an SMB share

1. In Home Assistant, go to **Settings → System → Storage → Add network storage**.
2. Enter `jdownloader` for **Name**, set **Usage** to **Share** and choose **Samba/Windows (CIFS)**.
3. Under **Server**, enter the hostname or IP address of the SMB server. Under **Remote share**, enter the share name exported by the server. Use an account that can write to that share.
4. If all downloads must stay on network storage, enable **Require SMB or NFS storage** in the App configuration before starting the App.
5. Start the App, add a small test file, and check that its package destination is under `/output/jdownloader`. Download it, then verify its presence and size on the SMB server after JDownloader shows **Finished**.

See [App documentation](../jdownloader/DOCS.md#cifs-write-permissions) for the CIFS permissions used by this version.

The App validates its options before creating the download directory and rejects malformed options or a non-boolean value for **Require SMB or NFS storage**. When enabled, it checks the destination filesystem at startup and stops without creating a local download directory if the SMB or NFS mount is unavailable or invalid. This check does not continuously monitor storage after startup. Stop the App before removing or changing a network mount, and start it again after the mount is ready.

To limit the Java heap, add a single `-Xmx` value, such as `-Xmx512m`, to the persistent `/config/JDownloader2.vmoptions` file and restart the App. Other App components also use memory.

## Configuration and upgrades

The Store App keeps its settings and history in its own `/config` volume. Back up the App before upgrading, migrating or importing an existing configuration. If you have the local prototype `local_jdownloader` installed, the Store App starts with a separate configuration. Stop the old instance before importing settings or running the same download queue in the Store App.

### Backups and restore

A completed App backup preserves its persistent configuration, including JDownloader settings and history under `/config`, but excludes downloads under `/output/jdownloader`.

- **Local storage:** Files in the local `/share` may be included separately through shared-folder backups.
- **SMB/NFS storage:** Shared-folder backups exclude files on Home Assistant-managed SMB/NFS mounts. Back up those files separately on the file server.

A cold backup temporarily stops a running App. Supervisor attempts to start it again afterwards, but an active download may not resume. After restoring, if you use network storage, verify that it is available and check each package destination before resuming downloads. The restored download list and history may not match files currently on local storage or the network server.

Backups may contain sensitive settings and account information. Protect backup files and keep the Home Assistant recovery key secure.

## Troubleshooting

- **Installer reports `401 Unauthorized`.** Check that the GitHub Packages container named `home-assistant-jdownloader-app` is public and carries the image tag matching the App version.
- **The desktop does not open.** Check that the App is running, then open **Open Web UI** from Home Assistant. Consult the App log if the page still fails to load.
- **The App log shows `ERROR: Unable to create download directory at ...`.** Check storage availability and write permissions. If a regular file occupies the destination, inspect it and back it up before making any change.
- **A completed download is missing from SMB.** Check the network storage status in Home Assistant, the package destination in JDownloader and write access on the SMB server.
- **A download prompts for a captcha.** You can link an account from JDownloader's MyJDownloader settings to use the optional [MyJDownloader service](https://my.jdownloader.org/).

See the [security policy](../SECURITY.md) for vulnerability reporting and [third-party notices](../NOTICE.md) for the software included in the image.
