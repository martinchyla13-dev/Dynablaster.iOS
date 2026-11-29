#include "../dospad/Main/DynaControlGeometry.h"
#include <assert.h>
#include <stdio.h>

int main(void)
{
    assert(DynaDirectionForOffset((DynaPoint){0, 0}, 12, 1, DynaNeutral) == DynaNeutral);
    assert(DynaDirectionForOffset((DynaPoint){11, 0}, 12, 1, DynaNeutral) == DynaNeutral);
    assert(DynaDirectionForOffset((DynaPoint){11, 0}, 12, 2, DynaNeutral) == DynaRight);
    assert(DynaDirectionForOffset((DynaPoint){11, 0}, 12, 1, DynaRight) == DynaRight);
    assert(DynaDirectionForOffset((DynaPoint){8, 0}, 12, 1, DynaRight) == DynaNeutral);
    assert(DynaDirectionForOffset((DynaPoint){-150, 0}, 12, 1, DynaRight) == DynaLeft);
    assert(DynaDirectionForOffset((DynaPoint){0, -150}, 12, 1, DynaLeft) == DynaUp);
    assert(DynaDirectionForOffset((DynaPoint){0, 150}, 12, 1, DynaUp) == DynaDown);
    assert(DynaDirectionForOffset((DynaPoint){20, 22}, 12, 1, DynaRight) == DynaRight);
    assert(DynaDirectionForOffset((DynaPoint){20, 27}, 12, 1, DynaRight) == DynaDown);

    DynaPoint far = {300, 400};
    DynaPoint visual = DynaLimitOffset(far, 32);
    assert(fabs(hypot(visual.x, visual.y) - 32) < 0.0001);
    assert(DynaDirectionForOffset(far, 45, 1, DynaNeutral) == DynaDown);
    visual = DynaLimitOffset((DynaPoint){4, 3}, 32);
    assert(visual.x == 4 && visual.y == 3);

    DynaRect stretched = DynaGameRect(840, 390, 1);
    assert(stretched.x == 0 && stretched.y == 0 && stretched.width == 840 && stretched.height == 390);
    DynaRect original = DynaGameRect(840, 390, 0);
    assert(original.width == 520 && original.height == 390 && original.x == 160 && original.y == 0);
    original = DynaGameRect(320, 400, 0);
    assert(original.width == 320 && original.height == 240 && original.x == 0 && original.y == 80);

    DynaPoint edge = DynaControlCenter((DynaPoint){1.2, -0.3}, 840, 390, 38);
    assert(edge.x == 802 && edge.y == 38);
    DynaPoint resized = DynaControlCenter((DynaPoint){1, 0}, 840, 390, 56);
    assert(resized.x == 784 && resized.y == 56);
    DynaPoint mirroredInsets = DynaControlCenter((DynaPoint){0.5, 0.5}, 840, 390, 38);
    assert(mirroredInsets.x == 420 && mirroredInsets.y == 195);

    puts("Directional dead zone, hysteresis, reversals, travel, display and control geometry passed.");
}
