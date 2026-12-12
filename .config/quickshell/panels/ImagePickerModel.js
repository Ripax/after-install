function nameForPath(path) {
  return String(path || "").split("/").pop().replace(/\.[^/.]+$/, "")
}
function fileUrl(path) {
  return path ? "file://" + String(path).split("/").map(encodeURIComponent).join("/") : ""
}
function labelForPath(path) {
  return nameForPath(path).replace(/[-_]+/g, " ").replace(/\b\w/g, function(m) { return m.toUpperCase() })
}
function preparePresetsCommand(home, root) {
  var themes = home + "/.config/quickshell/themes"
  var args = ["python3", home + "/.config/quickshell/services/wallpaper-theme.py", "prepare-presets",
              root.themeRoot, themes,
              ""].concat(root.wallpaperSourcePaths || [])
  return args.map(function(value) { return "'" + String(value).replace(/'/g, "'\\''") + "'" }).join(" ")
}
function currentWallpaperForOutput(text, screenName) {
  var rows = String(text || "").split("\n"), fallback = ""
  var marker = "currently displaying: image: "
  for (var index = 0; index < rows.length; index++) {
    var position = rows[index].indexOf(marker)
    if (position < 0) continue
    var path = rows[index].substring(position + marker.length).trim()
    if (!fallback) fallback = path
    if (screenName && rows[index].indexOf(": " + screenName + ":") >= 0) return path
  }
  return fallback
}
function themeRowsInRoots(text, home) {
  var roots = [home + "/.config/aether/themes/", home + "/.config/quickshell/themes/"]
  return String(text || "").split("\n").every(function(row) {
    if (!row) return true
    var directory = row.split("\t")[2] || ""
    return roots.some(function(root) { return directory.indexOf(root) === 0 })
  })
}
function paletteForText(text) {
  var colors = {}, result = [], lines = String(text || "").split("\n")
  for (var index = 0; index < lines.length; index++) {
    var match = lines[index].match(/^\s*([A-Za-z0-9_]+)\s*=\s*"(#[0-9a-fA-F]{6}(?:[0-9a-fA-F]{2})?)"/)
    if (match) colors[match[1]] = match[2]
  }
  var names = ["red", "green", "yellow", "blue", "magenta", "cyan"]
  for (var colorIndex = 0; colorIndex < names.length; colorIndex++) {
    var color = colors["color" + (colorIndex + 1)] || colors[names[colorIndex]]
    if (color) result.push(color)
  }
  return result
}
function loadRows(rows) {
  var images = [], seen = {}, paths = String(rows || "").split("\n")
  for (var i = 0; i < paths.length; i++) {
    var row = paths[i]; if (!row) continue
    var columns = row.split("\t"), path = columns[0]; if (!path) continue
    var fileName = path.split("/").pop(); if (seen[fileName]) continue
    seen[fileName] = true
    images.push({
      filePath: path,
      fileName: fileName,
      thumbnailPath: columns[1] || path,
      // optional 3rd column (theme scan only): the theme directory, used to
      // lazily fetch author/palette for the focused theme without slowing the scan
      dir: columns[2] || ""
    })
  }
  return images
}
function itemMatches(images, index, filterText) {
  if (!Array.isArray(images) || index < 0 || index >= images.length) return false
  var needle = String(filterText || "").toLowerCase(); if (!needle) return true
  var path = String(images[index].filePath || "")
  return nameForPath(path).toLowerCase().indexOf(needle) !== -1
      || labelForPath(path).toLowerCase().indexOf(needle) !== -1
}
function matchCount(images, filterText) {
  if (!Array.isArray(images)) return 0
  if (!String(filterText || "")) return images.length
  var c = 0
  for (var i = 0; i < images.length; i++) if (itemMatches(images, i, filterText)) c++
  return c
}
function firstMatchingIndex(images, filterText) {
  for (var i = 0; i < images.length; i++) if (itemMatches(images, i, filterText)) return i
  return -1
}
function filteredPosition(images, index, filterText) {
  if (!filterText) return index
  var pos = 0
  for (var i = 0; i < index; i++) if (itemMatches(images, i, filterText)) pos++
  return pos
}
function selectedFilteredPosition(images, selectedIndex, filterText) {
  if (!filterText) return selectedIndex
  return itemMatches(images, selectedIndex, filterText) ? filteredPosition(images, selectedIndex, filterText) : 0
}
function indexForSelectedImage(images, selectedImage) {
  for (var i = 0; i < images.length; i++) if (images[i].filePath === selectedImage) return i
  return 0
}
function nextSelectedIndexForFilter(images, selectedIndex, filterText) {
  if (itemMatches(images, selectedIndex, filterText)) return selectedIndex
  return firstMatchingIndex(images, filterText)
}
