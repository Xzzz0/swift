#include "spotify/CredentialStore.h"

#include "spotify/SpotifyError.h"

#include <QJsonDocument>
#include <QJsonObject>
#include <QTimeZone>
#include <qt6keychain/keychain.h>
#include <QCoroSignal>

namespace swift {

namespace {

SpotifyError storeError(const QString &operation, const QString &detail)
{
    return {SpotifyError::Kind::Credentials,
            QStringLiteral("Could not %1 the saved Spotify login: %2").arg(operation, detail)};
}

} // namespace

QByteArray StoredCredentials::toJson() const
{
    if (!server.isEmpty()) {
        return QJsonDocument(QJsonObject {
            {QStringLiteral("server"), server},
            {QStringLiteral("userID"), userId},
            {QStringLiteral("userName"), userName},
            {QStringLiteral("accessToken"), accessToken},
        }).toJson(QJsonDocument::Compact);
    }
    QJsonObject object {
        {QStringLiteral("clientID"), clientId},
        {QStringLiteral("refreshToken"), refreshToken},
        {QStringLiteral("authorizationVersion"), authorizationVersion},
    };
    if (!playbackLogin.isEmpty()) {
        object.insert(QStringLiteral("playbackLogin"), playbackLogin);
    }
    if (!accessToken.isEmpty() && accessTokenExpiration.isValid()) {
        object.insert(QStringLiteral("accessToken"), accessToken);
        object.insert(QStringLiteral("accessTokenExpiration"), accessTokenExpiration.toMSecsSinceEpoch());
    }
    return QJsonDocument(object).toJson(QJsonDocument::Compact);
}

std::optional<StoredCredentials> StoredCredentials::fromJson(const QByteArray &json)
{
    const QJsonObject object = QJsonDocument::fromJson(json).object();
    StoredCredentials credentials;
    credentials.clientId = object.value(QStringLiteral("clientID")).toString();
    credentials.refreshToken = object.value(QStringLiteral("refreshToken")).toString();
    credentials.authorizationVersion = object.value(QStringLiteral("authorizationVersion")).toInt();
    credentials.playbackLogin = object.value(QStringLiteral("playbackLogin")).toString();
    credentials.accessToken = object.value(QStringLiteral("accessToken")).toString();
    if (const qint64 expiration = object.value(QStringLiteral("accessTokenExpiration")).toInteger(); expiration > 0) {
        credentials.accessTokenExpiration = QDateTime::fromMSecsSinceEpoch(expiration, QTimeZone::UTC);
    }
    credentials.server = object.value(QStringLiteral("server")).toString();
    credentials.userId = object.value(QStringLiteral("userID")).toString();
    credentials.userName = object.value(QStringLiteral("userName")).toString();
    if (!credentials.server.isEmpty()) {
        return credentials;
    }
    // a login spotify revoked can still play through librespot's own
    if (credentials.clientId.isEmpty() || (credentials.refreshToken.isEmpty() && credentials.playbackLogin.isEmpty())) {
        return std::nullopt;
    }
    return credentials;
}

QString CredentialStore::accountName(Account account)
{
    switch (account) {
    case Account::Playback: return QStringLiteral("spotify-oauth");
    case Account::Library: return QStringLiteral("spotify-library-oauth");
    case Account::Jellyfin: break;
    }
    return QStringLiteral("jellyfin");
}

QCoro::Task<> CredentialStore::removeAll()
{
    co_await remove(Account::Playback);
    co_await remove(Account::Library);
}

namespace {

/// the raw item under service, or nullopt when there is none
QCoro::Task<std::optional<QByteArray>> readItem(const QString &service, const QString &key)
{
    QKeychain::ReadPasswordJob job(service);
    job.setAutoDelete(false);
    job.setKey(key);
    job.start();
    co_await qCoro(&job, &QKeychain::Job::finished);
    if (job.error() == QKeychain::EntryNotFound) {
        co_return std::nullopt;
    }
    if (job.error() != QKeychain::NoError) {
        throw storeError(QStringLiteral("load"), job.errorString());
    }
    co_return job.binaryData();
}

/// deletes the item under service; none there is fine
QCoro::Task<> deleteItem(const QString &service, const QString &key)
{
    QKeychain::DeletePasswordJob job(service);
    job.setAutoDelete(false);
    job.setKey(key);
    job.start();
    co_await qCoro(&job, &QKeychain::Job::finished);
    if (job.error() != QKeychain::NoError && job.error() != QKeychain::EntryNotFound) {
        throw storeError(QStringLiteral("delete"), job.errorString());
    }
}

} // namespace

QCoro::Task<std::optional<StoredCredentials>> KeychainCredentialStore::load(Account account)
{
    std::optional<QByteArray> data = co_await readItem(service(), accountName(account));
    if (!data) {
        // a login saved before the rename: move it under the new name
        data = co_await readItem(legacyService(), accountName(account));
        if (!data) {
            co_return std::nullopt;
        }
        const auto legacy = StoredCredentials::fromJson(*data);
        if (!legacy) {
            co_return std::nullopt;
        }
        co_await save(account, *legacy);
        // a copy left behind is removed again on logout, which deletes both names
        co_await deleteItem(legacyService(), accountName(account));
        co_return legacy;
    }
    const auto credentials = StoredCredentials::fromJson(*data);
    if (!credentials) {
        throw storeError(QStringLiteral("load"), QStringLiteral("it is damaged."));
    }
    co_return credentials;
}

QCoro::Task<> KeychainCredentialStore::save(Account account, StoredCredentials credentials)
{
    QKeychain::WritePasswordJob job(service());
    job.setAutoDelete(false);
    job.setKey(accountName(account));
    job.setBinaryData(credentials.toJson());
    job.start();
    co_await qCoro(&job, &QKeychain::Job::finished);
    if (job.error() != QKeychain::NoError) {
        throw storeError(QStringLiteral("save"), job.errorString());
    }
}

QCoro::Task<> KeychainCredentialStore::remove(Account account)
{
    co_await deleteItem(service(), accountName(account));
    // else load() would find the login saved before the rename and move it back
    co_await deleteItem(legacyService(), accountName(account));
}

QCoro::Task<std::optional<StoredCredentials>> MemoryCredentialStore::load(Account account)
{
    const auto found = items.constFind(account);
    co_return found == items.cend() ? std::nullopt : std::optional(*found);
}

QCoro::Task<> MemoryCredentialStore::save(Account account, StoredCredentials credentials)
{
    items.insert(account, credentials);
    co_return;
}

QCoro::Task<> MemoryCredentialStore::remove(Account account)
{
    items.remove(account);
    co_return;
}

} // namespace swift
