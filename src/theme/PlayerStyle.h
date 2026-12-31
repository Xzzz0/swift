#pragma once

#include "theme/MaterialScheme.h"

#include <QCache>
#include <QColor>
#include <QList>
#include <QSet>
#include <QObject>
#include <QUrl>
#include <QVariantAnimation>
#include <QtQml/qqmlregistration.h>

class QQmlEngine;
class QJSEngine;

namespace swift {

class ArtworkCache;
class PlaybackController;
class Theme;
struct WeightedPalette;

/// the playing cover's colours: its palette for the visualizers and the
/// backdrop, and material schemes seeded from it for the player surfaces.
/// changes cross-fade, and the old colours stay until the new ones are ready.
/// the palette and the schemes are worked out off the gui thread and kept
/// per cover: seeding the two schemes took up to a tenth of a second, and on
/// the gui thread every song change dropped frames.
class PlayerStyle : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(QList<QColor> palette READ palette NOTIFY paletteChanged FINAL)
    Q_PROPERTY(QList<qreal> weights READ weights NOTIFY paletteChanged FINAL)
    /// where the palette is heading, before any fade has got there
    Q_PROPERTY(QList<QColor> targetPalette READ targetPalette NOTIFY paletteChanged FINAL)
    Q_PROPERTY(QColor primary READ primary NOTIFY paletteChanged FINAL)
    Q_PROPERTY(QColor secondary READ secondary NOTIFY paletteChanged FINAL)
    /// follows the app's light or dark
    Q_PROPERTY(swift::MaterialScheme *scheme READ scheme CONSTANT FINAL)
    /// always dark, for the immersive player
    Q_PROPERTY(swift::MaterialScheme *darkScheme READ darkScheme CONSTANT FINAL)

public:
    PlayerStyle(PlaybackController *player, Theme *theme, ArtworkCache *artwork, QObject *parent = nullptr);
    ~PlayerStyle() override;

    static PlayerStyle *instance();
    static PlayerStyle *create(QQmlEngine *, QJSEngine *);

    QList<QColor> palette() const { return m_palette; }
    QList<qreal> weights() const { return m_weights; }
    QList<QColor> targetPalette() const { return m_to.palette; }
    QColor primary() const { return m_palette.value(0); }
    QColor secondary() const { return m_palette.value(1); }
    MaterialScheme *scheme() const { return m_scheme; }
    MaterialScheme *darkScheme() const { return m_darkScheme; }

signals:
    void paletteChanged();
    /// the palette has a new destination: a new cover's (sweep, the backdrop
    /// pours it in) or the theme reseeded (no sweep, it is simply there)
    void retargeted(bool sweep);

private:
    struct Target {
        QList<QColor> palette;
        QList<qreal> weights;
        MaterialScheme::Roles light;
        MaterialScheme::Roles dark;
    };

    void artworkChanged();
    /// works out a cover's colours into m_targets; takes them up if it is
    /// still the playing one by then
    void resolve(const QUrl &url);
    /// the songs a skip either way would reach, worked out ahead, so their
    /// colours are there the moment the button is pressed
    void prewarm();
    /// the selected theme's colours, for a song with no cover, one that will
    /// not load, or nothing playing
    void adoptFallback();
    Target themeTarget() const;
    void retarget(Target target);
    void step(qreal progress);
    /// pure, so it may run on any thread
    static Target targetFor(const QList<QColor> &palette, const QList<qreal> &weights, bool dark);
    static Target targetFor(const WeightedPalette &palette, bool dark);

    PlaybackController *m_player;
    Theme *m_theme;
    ArtworkCache *m_artwork;
    MaterialScheme *m_scheme;
    MaterialScheme *m_darkScheme;
    QUrl m_artworkUrl;
    /// each cover's colours, for the theme's light or dark at the time
    QCache<QUrl, Target> m_targets {128};
    QSet<QUrl> m_resolving;
    Target m_fallback;
    /// showing the theme's colours rather than a cover's
    bool m_onFallback = true;

    QList<QColor> m_palette;
    QList<qreal> m_weights;
    Target m_from;
    Target m_to;
    QVariantAnimation m_transition;
};

} // namespace swift
