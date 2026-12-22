// Add new builds at the TOP of the list.
// Set `latest: true` only on the newest build.
//
// Template for a new build:
// {
//   version: "3.2.1-9050ab5",
//   date: "2026-12-22",
//   latest: true,
//   download: "https://drive.google.com/file/d/YOUR_FILE_ID/view?usp=sharing",
//   notes: "One UI 8.0 (Android 16) • Based on Galaxy S24",
//   changelog: [
//     "Fixed ...",
//   ],
// },

window.UN1CA_BUILDS = [
  {
    version: "3.2.1-e20416d",
    date: "2026-12-16",
    latest: true,
    download: "https://drive.google.com/file/d/165M07sf4VVD62PKO00-bBO4vZoDpTQZq/view?usp=sharing",
    notes: "One UI 8.0 (Android 16) • Based on Galaxy S24",
    changelog: [
      "Fixed high battery/CPU drain during Bluetooth music playback",
      "Fixed battery capacity and usage stats calibration",
    ],
  },
  {
    version: "Initial build",
    date: "2026-12-15",
    latest: false,
    download: "https://drive.google.com/file/d/1vwx4MCqxxTkD1tTWXjyhCVm82kTomwIm/view?usp=sharing",
    notes: "One UI 8.0 (Android 16) • First public build for Galaxy M55 5G (m55xq)",
    changelog: [
      "Initial One UI 8.0 port for Galaxy M55 5G (SM-M556E)",
    ],
  },
];
