#ifndef DYNA_CONTROL_GEOMETRY_H
#define DYNA_CONTROL_GEOMETRY_H

#include <math.h>
#include <stdint.h>

typedef enum { DynaNeutral, DynaLeft, DynaRight, DynaUp, DynaDown } DynaDirection;

typedef struct { double x, y; } DynaPoint;
typedef struct { double x, y, width, height; } DynaRect;
typedef struct {
    uintptr_t touch;
    DynaPoint origin;
    DynaDirection direction;
} DynaStickState;

static inline double DynaClamp(double value, double minimum, double maximum)
{
    return fmax(minimum, fmin(maximum, value));
}

static inline DynaRect DynaGameRect(double width, double height, int stretch)
{
    if (stretch) return (DynaRect){0, 0, width, height};
    double w = fmin(width, height * 4.0 / 3.0);
    double h = w * 3.0 / 4.0;
    return (DynaRect){(width - w) / 2, (height - h) / 2, w, h};
}

static inline DynaRect DynaFloatingZone(DynaRect game, double widthFraction)
{
    // Start below the top controls and leave space for the system gesture at the bottom.
    return (DynaRect){game.x, game.y + 38, game.width * widthFraction,
                      fmax(0, game.height - 46)};
}

static inline DynaPoint DynaLimitOffset(DynaPoint offset, double radius)
{
    double distance = hypot(offset.x, offset.y);
    if (distance <= radius) return offset;
    return (DynaPoint){offset.x * radius / distance, offset.y * radius / distance};
}

static inline DynaDirection DynaDirectionForOffset(DynaPoint offset, double deadZone,
                                                   double sensitivity, DynaDirection previous)
{
    double threshold = deadZone / sensitivity;
    if (previous != DynaNeutral) threshold *= 0.75;
    if (hypot(offset.x, offset.y) <= threshold) return DynaNeutral;
    double x = fabs(offset.x);
    double y = fabs(offset.y);
    // Keep the held axis near a diagonal, while allowing instant reversal on that axis.
    if (previous == DynaLeft || previous == DynaRight) x *= 1.18;
    if (previous == DynaUp || previous == DynaDown) y *= 1.18;
    if (x >= y) return offset.x < 0 ? DynaLeft : DynaRight;
    return offset.y < 0 ? DynaUp : DynaDown;
}

static inline int DynaStickBegin(DynaStickState *stick, uintptr_t touch, DynaPoint origin)
{
    if (stick->touch || !touch) return 0;
    *stick = (DynaStickState){touch, origin, DynaNeutral};
    return 1;
}

static inline DynaPoint DynaStickMove(DynaStickState *stick, DynaPoint point,
                                     double deadZone, double sensitivity)
{
    DynaPoint offset = {point.x - stick->origin.x, point.y - stick->origin.y};
    stick->direction = DynaDirectionForOffset(offset, deadZone, sensitivity, stick->direction);
    return offset;
}

static inline int DynaStickEnd(DynaStickState *stick, uintptr_t touch)
{
    if (!touch || stick->touch != touch) return 0;
    *stick = (DynaStickState){0};
    return 1;
}

static inline DynaPoint DynaControlCenter(DynaPoint normalized, double width, double height,
                                           double hitRadius)
{
    double insetX = fmin(hitRadius, width / 2);
    double insetY = fmin(hitRadius, height / 2);
    return (DynaPoint){insetX + DynaClamp(normalized.x, 0, 1) * (width - 2 * insetX),
                       insetY + DynaClamp(normalized.y, 0, 1) * (height - 2 * insetY)};
}

#endif
