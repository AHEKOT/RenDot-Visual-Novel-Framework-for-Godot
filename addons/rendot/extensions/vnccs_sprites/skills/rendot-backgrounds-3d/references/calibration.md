# Infer space and match the camera

## Evidence before construction

Keep the original frame, crop and aspect. Record the source width and height, whether coordinates are pixels or fractions, the pixel aspect and whether an image has been flipped, letterboxed or downsampled. Work in a common undistorted frame. With photos, use lens metadata if available and check straight edges for radial distortion before interpreting vanishing points. For a panorama establish the projection and convert the directions to a common world or matched perspective views. A wide rectilinear lens cannot reproduce a full panorama.

Inventory the ground contacts, horizon, openings, columns, rooflines, repeated boards, grout, prop sizes, cast shadows and overlaps. Include the visual weight of negative space. Mark fixed structure, removable props, reflections, shadows, decals and people separately. Use a second illustration to resolve ambiguities such as which side of a doorway a handle is on. Keep alternate lighting states separate from geometric evidence.

Record a handful of reliable landmarks at several depths and spread them across the frame. Reserve some for evaluation. A useful row contains a view ID, object and exact corner, source pixel, physical constraint, confidence and tolerance. Give priority to straight architectural edges and repeated structures. Estimate the uncertainty of a broad painted contour in pixels. Avoid calibrating to a soft shadow or an ambiguous brush stroke.

## Solve perspective

Use metres, Z up, a camera facing local −Z with local +Y up, and source pixels from the top left. The examples look along world +Y for an unturned shot. Keep world axes stable across rooms.

1. Extend at least two well-separated lines per parallel family. For homogeneous pixel points, a line is `cross(p1,p2)` and a vanishing point is `cross(line1,line2)` divided by its third component. Prefer a robust intersection from multiple pairs. A near-zero third component indicates a vanishing direction at infinity.
2. Join the vanishing points of two level directions for the horizon. Use vertical edges for roll and convergence. Parallel verticals often indicate an off-axis, level camera. Check a shifted lens before pitching it.
3. Estimate principal point `c=(cx,cy)` from the full frame and crop. With square pixels and perpendicular world directions vanishing at `a,b`, start with `f² = −dot(a−c,b−c)`. Reject negative or poorly conditioned estimates. With one vanishing point the focal length needs another constraint. Try a range using a known span, a second view or a plan. A lens in millimetres alone does not define the field of view.
4. Back-project each finite direction as `normalize(((u−cx)/f, −(v−cy)/f, −1))` in camera coordinates. Choose signs from occlusion, orthogonalize the axes and keep a right-handed basis. Set the orientation and test against the held-out lines. For a level forward shot, a known object height H with top and foot at the same depth gives `depth = f H / (v_foot−v_top)`. On a ground plane the eye height is `depth (v_foot−cy) / f`.
5. Establish scale using a measured doorway, modular tile, vehicle, person or plan. Check at least one other reference. If unknown, choose a plausible scale explicitly and preserve ratios. Fix the floor elevation and camera pose before placing loose props.

For Blender with horizontal fit, square pixels and a 36 mm sensor use the following relationships. A uniform resize multiplies f, cx, cy and all pixel observations by the same factor. Cropping subtracts the crop origin from the principal point.

```text
lens_mm       = 36 * f / width
shift_x       = (width / 2 - cx) / width
shift_y       = (cy - height / 2) / width
horizontalFOV = 2 * atan(width / (2*f))    [centered lens]
u = cx + f * X / Y
v = cy + f * (eye_z - Z) / Y
X = (u - cx) * Y / f
Z = eye_z - (v - cy) * Y / f
```

The last four equations assume an eye at `(0,0,eye_z)` looking horizontally along +Y. For an arbitrary pose use [backdrop.py](../scripts/backdrop.py). From the eye E, direction d, plane point P and normal n, the ray hits at `E + d * dot(P−E,n) / dot(d,n)`. Reject parallel rays and negative distances. Near the horizon the floor intersection is ill-conditioned. Use a wall or measured depth instead.

## Resolve ambiguous drawings

- For orthographic or isometric art, parallel families stay parallel. Set an orthographic camera with known world span, fit orientation from foreshortening, and place depths by overlap and plan. Rays have parallel directions and different origins. The included ray helper is perspective-only.
- For inconsistent hand perspective, fit the dominant structure and high-value silhouettes first. Use local modeling choices such as a tapered plinth or shifted prop only when all important views support them. Preserve straight floors, usable circulation and plausible thickness. If the inconsistency remains, record it.
- For multiple views, label shared anchors once in world space. Solve a separate camera per image. Intersect rays from distinct viewpoints by closest approach, confirm positive depths and minimize the combined image residual. Hold world scale and one pose fixed to avoid arbitrary drift. Refit the cameras after moving shared walls.
- Treat an unobstructed reference as a texture source only where the surface identification is reliable. Interpolating projected UVs over a large oblique face distorts the interior. Rectify it into plane coordinates, subdivide until the midpoint error is below the visible tolerance, or use homogeneous projective coordinates with a depth test. Split along occlusion boundaries.

## Diagnose residuals

Overlay the clay silhouette on the reference at identical resolution. For each anchor compute `sqrt((u_pred−u_ref)²+(v_pred−v_ref)²)`. Compare central tendency and worst error by depth group. Look at the signed error field too.

| Error | Check first |
| --- | --- |
| Constant displacement across the frame | Crop origin and camera shift |
| Opposite errors at the two edges | Lens, sensor fit and aspect |
| Drift increasing with height | Roll, pitch and vertical convergence |
| Near plane drifts while far plane holds | Eye translation, scale and parallax |
| One object misses in every view | Its footprint, pivot, thickness or scale |
| Errors curve toward corners | Lens distortion or a drawn multi-perspective frame |
| Good front, implausible reverse | Hidden supports, projection spill and duplicated silhouettes |

Use the actual delivery resolution when agreeing a tolerance. For crisp line work a useful goal is within one visible stroke at important edges. Inspect the side camera even if every front anchor fits.
