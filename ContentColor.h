#pragma once

#include <algorithm>

#include <QColor>
#include <QImage>
#include <QObject>
#include <QtQml/qqmlregistration.h>

// The overall colour of a picture of a component's content (ComponentFrame), to pick its tab's colour from
// (ComponentColors.nearest()). Whites, greys and blacks barely count: a web page is mostly white, and its colour is
// in the rest. Transparent when there's hardly any colour at all (ComponentColors then gives white).
class ContentColor : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

public:
    using QObject::QObject;

    Q_INVOKABLE QColor of(const QImage &image) const
    {
        double r = 0, g = 0, b = 0, total = 0;
        for (int y = 0; y < image.height(); ++y) {
            for (int x = 0; x < image.width(); ++x) {
                const QColor c = image.pixelColor(x, y);
                // How colourful it is: 0 for white, grey and black
                const double weight = (std::max({c.redF(), c.greenF(), c.blueF()})
                                       - std::min({c.redF(), c.greenF(), c.blueF()})) * c.alphaF();
                r += c.redF() * weight;
                g += c.greenF() * weight;
                b += c.blueF() * weight;
                total += weight;
            }
        }
        // Less than about 5% of it fully colourful
        if (total < 0.05 * image.width() * image.height())
            return Qt::transparent;
        return QColor::fromRgbF(r / total, g / total, b / total);
    }
};
