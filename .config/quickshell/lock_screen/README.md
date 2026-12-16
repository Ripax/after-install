# Secondary lock screens

Settings > Lock screen provides separate layout editors for authentication and
secondary widget screens. The layout selector offers Manual (the default for
existing settings) and Auto grid. Grid arranges enabled panels in order without
overlap, adapts to each output, and scrolls vertically when needed. Switching
between modes preserves manual positions. In Manual mode, use the secondary
preview to drag enabled panels in two dimensions. Select a panel with the target button in its row to bring it
above overlapping preview handles; focused handles also accept arrow keys.
Positions are saved as fractions of the available space and apply to every
secondary output. Select a panel in the preview or list to adjust its width and
height as percentages of the screen; Auto size clears that panel's size override.
Grid limits those preferences to each cell; manual sizes are limited by the
available screen or stack. The preview uses a 16:9 sample screen, synthetic data
and wallpaper; panel sizes and wrapping differ on real outputs. Its outlines
mark draggable panel bounds. Panels are clamped to the screen, but manually
positioned panels can overlap each other or the remaining
stack, so arrange them for the smallest output in use. Long notification,
news, and calendar content can scroll when constrained.

Existing settings retain the original layout until a panel is moved: gold is at
the top left, notifications, player and weather are at the bottom, and other
panels use the scrollable central stack. Unmoved stack entries can still be
reordered with their handles or arrow buttons. Checkboxes control visibility;
reset restores the original order, visibility, positions, and sizes without
changing the selected mode. The password and
authentication errors remain together and cannot be hidden. Photo and black
modes do not have configurable widgets.

Panel background opacity darkens only the secondary widget backgrounds; panel
blur samples the wallpaper behind each panel and does not blur panel text. Both
default to zero, preserving transparent backgrounds. The Transparent panels
action resets both without changing saved wallpaper settings. The separate wallpaper
blur and dimming settings continue to apply to the authentication wallpaper
and the background of secondary widget screens. Panel blur needs a GPU-backed
Qt Quick renderer.

When enabled,
power shows the system battery level and charging state; weather shows current
conditions, location and whether cached data is offline; player shows the
current track, artist and playback state. Notifications default to Privacy mode,
which shows only the count. In Settings > Lock screen, Open mode also permits
read-only browsing of up to 50 retained Mako notifications on secondary widget
screens. App names and message contents are visible to anyone near the display.
SwayNC currently provides a count only. These panels are read-only and can
be seen by anyone viewing a secondary display while the session is locked.
Weather follows the configured temperature units and refreshes once per minute
while the enabled panel is in use, using the existing weather source. Player
metadata and weather location may be sensitive, so enable them deliberately.
Unavailable sources display an unavailable or empty state.

Photo mode scans `~/Pictures/wallpapers` by default. The directory can be
changed in Settings > Lock screen; an empty field uses the default. `~` and
`~/...` are expanded to the current user's home directory. The slideshow
advances in sorted order every 30 seconds by default; the configurable interval
is 5 to 86400 seconds. The scanner examines at most 2048 directory entries
and keeps at most 200 regular JPG, JPEG, PNG, WebP or BMP files. It does not
recurse or follow symbolic links. An empty or unavailable directory falls back
to the output wallpaper and then the configured fallback wallpaper. Directory
contents are rescanned every five minutes while photo mode is active.

Widget mode accepts HTTP or HTTPS URLs without URL userinfo. Leave a field
empty to use its original default. These must be feed or API endpoints, not
ordinary web pages:

- News: RSS 2.0 XML with `channel/item/title` and a timezone-qualified RFC
  2822 `pubDate`, or Atom XML in the `http://www.w3.org/2005/Atom` namespace
  with `entry/title` and a timezone-qualified ISO 8601 `published` or
  `updated`. At most five valid stories are displayed. The default is
  `https://feeds.bbci.co.uk/news/rss.xml`.
- Gold: Gold API-compatible JSON with `symbol: "XAU"`, `currency: "USD"`,
  a positive numeric `price`, and timezone-qualified ISO 8601 `updatedAt`.
  The value is USD per troy ounce. The default is
  `https://api.gold-api.com/price/XAU`.
- Stock: Yahoo Finance chart-compatible JSON containing
  `chart.result[0].meta` with a nonempty `symbol`, `instrumentType` of
  `INDEX` or `EQUITY`, three-letter `currency`, positive
  `regularMarketPrice`, and Unix-seconds `regularMarketTime`. For example,
  `https://query1.finance.yahoo.com/v8/finance/chart/AAPL?range=1d&interval=1d`.
  Index values are shown as points and equities as currency per share. The
  default is the USD S&P 500 chart for `^GSPC`.

Responses are limited to 1 MiB and each request has an 8-second timeout.
Feeds refresh every five minutes while widgets are active; the EUR/USD source
remains the built-in ExchangeRate-API. Failed feeds show an offline or cached
status independently. Authenticated endpoints requiring request headers are not
supported. Query parameters are accepted, but URLs are stored in the user's
settings cache (not encrypted), so avoid putting secrets in them.