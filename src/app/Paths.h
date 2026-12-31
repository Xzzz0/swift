#pragma once

#include <QString>

namespace swift::paths {

/// $XDG_DATA_HOME/Swift, created on first use: what the app keeps of the
/// person's, such as their local playlists.
QString dataDirectory();
/// $XDG_CACHE_HOME/Swift, for artwork and other things safe to delete.
QString cacheDirectory();
/// moves what the app kept while it was still called Swiftify (settings, data
/// and cache) to its Swift places, once: only where nothing is there yet.
void migrateFromSwiftify();

} // namespace swift::paths
