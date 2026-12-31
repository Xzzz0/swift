#include "app/Paths.h"

#include <QDir>
#include <QFileInfo>
#include <QSettings>
#include <QStandardPaths>

namespace swift::paths {

namespace {

QString ensured(const QString &path)
{
    QDir().mkpath(path);
    return path;
}

/// renames old to new when old exists and new does not. a folder that is
/// already there takes over whatever of the old one it lacks, so something
/// made under the new name first never strands the rest.
void moveIfFresh(const QString &oldPath, const QString &newPath)
{
    const QFileInfo oldInfo(oldPath);
    if (!oldInfo.exists()) {
        return;
    }
    if (!QFileInfo::exists(newPath)) {
        QDir().mkpath(QFileInfo(newPath).absolutePath());
        QDir().rename(oldPath, newPath);
        return;
    }
    if (!oldInfo.isDir() || !QFileInfo(newPath).isDir()) {
        return;
    }
    const QDir oldDir(oldPath);
    for (const QString &entry : oldDir.entryList(QDir::AllEntries | QDir::NoDotAndDotDot | QDir::Hidden)) {
        moveIfFresh(oldPath + u'/' + entry, newPath + u'/' + entry);
    }
    QDir().rmdir(oldPath);
}

} // namespace

QString dataDirectory()
{
    return ensured(QStandardPaths::writableLocation(QStandardPaths::GenericDataLocation)
                   + QStringLiteral("/Swift"));
}

QString cacheDirectory()
{
    return ensured(QStandardPaths::writableLocation(QStandardPaths::GenericCacheLocation)
                   + QStringLiteral("/Swift"));
}

void migrateFromSwiftify()
{
    const QString oldName = QStringLiteral("Swiftify");
    const QString newName = QStringLiteral("Swift");
    const QString oldSettings = QSettings(QSettings::IniFormat, QSettings::UserScope, oldName, oldName).fileName();
    const QString newSettings = QSettings(QSettings::IniFormat, QSettings::UserScope, newName, newName).fileName();
    moveIfFresh(oldSettings, newSettings);
    // the folder the old ini sat in, now empty
    QDir().rmdir(QFileInfo(oldSettings).absolutePath());
    for (const auto location : {QStandardPaths::GenericDataLocation, QStandardPaths::GenericCacheLocation}) {
        const QString base = QStandardPaths::writableLocation(location);
        moveIfFresh(base + u'/' + oldName, base + u'/' + newName);
    }
}

} // namespace swift::paths
