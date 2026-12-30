"""Parts of a muscle that a lifter trains on their own, cut out of the lit-muscle masks by place on the body at rest. Used by the app file and by
the stills, so both light the same skin. The body itself is not rebuilt for them.

chest_upper, chest_lower: the collar bone part of the chest and the rest of it. The edge between them runs from the breastbone, down and outwards, to the
front of the shoulder, about a third of the way down the chest."""
import numpy as np

PARTS = {'chest_upper': 'chest', 'chest_lower': 'chest'}


def part(name, P, v):
    """P: vertices at rest, z up. v: mask of the whole muscle. Returns the mask of the part, with an edge about 12 mm soft."""
    x, z = np.abs(P[:, 0]), P[:, 2]; edge = 1.402 - .16 * np.clip(x - .04, 0, .13); u = np.clip((z - edge) / .012 + .5, 0, 1); u = u * u * (3 - 2 * u); return v * (u if name == 'chest_upper' else 1 - u)
