"""Generate the landscape tray in mm with NumPy, SciPy and trimesh."""
from pathlib import Path
import numpy as np
from scipy.spatial import Delaunay
import trimesh

length, width = 138.3, 67.1
floor = 5.2
triangles = []


def rect(x, y, w, h, r, inset=0):
    # Subdivide long edges so the holes stay distinct in the planar triangulation.
    a, b = w/2-r, h/2-r
    ring = []
    for i, (cx, cy) in enumerate(((a,b),(-a,b),(-a,-b),(a,-b))):
        for t in np.linspace(i*np.pi/2, (i+1)*np.pi/2, 9):
            ring.append((x+cx+(r-inset)*np.cos(t), y+cy+(r-inset)*np.sin(t)))
        delta = np.array((-2*cx, 0) if i%2 == 0 else (0, -2*cy))
        end = ring[-1]
        n = int(np.ceil(np.linalg.norm(delta) / 1.4))
        ring.extend(end + delta*j/n for j in range(1, n))
    return np.round(ring, 5)


def at(loop, z):
    return np.column_stack((loop, np.full(len(loop), z)))


def panel(outline, holes, z, bottom=False):
    loops = [outline] + holes
    points = np.vstack(loops)
    owner = np.repeat(np.arange(len(loops)), list(map(len, loops)))
    faces = Delaunay(points).simplices
    ids = owner[faces]
    faces = faces[(ids[:, 0] == 0) | (np.ptp(ids, axis=1) != 0)]
    triangles.extend(at(points, z)[faces[:, ::-1] if bottom else faces])


def wall(lo, hi, z0, z1, inner=False):
    a, b = at(lo, z0), at(hi, z1)
    if inner:
        a, b = a[::-1], b[::-1]
    for i in range(len(a)):
        triangles.extend(((a[i-1], a[i], b[i]), (b[i], b[i-1], a[i-1])))


outer = (0, 0, 156, 84, 11)
base, top = rect(*outer), rect(*outer, inset=0.6)
wall(base, base, 0, floor-0.6)
wall(base, top, floor-0.6, floor)
openings = [rect(0, 0, 23, 50, 7)]
recesses, slots, stops = [], [], []
for s in (-1, 1):
    stops.append((15, s*(width/2+0.6+1.7), 52, 3.4, 1.5))
    pocket = rect(s*28, 0, 18.8, 55.2, 3.0)
    recesses.append(pocket)
    ends = [rect(s*28, y, 15.4, 4.2, 1.5) for y in (-23, 23)]
    slots.extend(ends)
    wall(pocket, pocket, 3, floor, True)
    panel(pocket, ends, 3)
    for t in (-1, 1):
        stops.append((s*(length/2+0.75+1.7), t*22.5, 3.4, 9, 1.5))
        openings.extend([rect(s*55, t*18.5, 26.6, 28.6, 4.5),
                         rect(s*51.2, t*37.2, 7, 3.8, 1.6),
                         rect(s*73.3, t*13.4, 3.8, 7, 1.6)])
for hole in openings:
    wall(hole, hole, 0, floor, True)
for hole in slots:
    wall(hole, hole, 0, 3, True)
panel(base, openings+slots, 0, bottom=True)
panel(top, openings+recesses+[rect(*s) for s in stops], floor)
for stop in stops:
    lo, hi = rect(*stop), rect(*stop, inset=0.6)
    wall(lo, lo, floor, floor+3.8)
    wall(lo, hi, floor+3.8, floor+4.4)
    panel(hi, [], floor+4.4)

mesh = trimesh.Trimesh(np.vstack(triangles), np.arange(len(triangles)*3).reshape(-1, 3))
assert mesh.is_volume and mesh.body_count == 1
assert mesh.euler_number == 2-2*(len(openings)+len(slots))
assert mesh.area_faces.min() > 0
out = Path(__file__).with_name('iPhone7-tray.stl')
mesh.export(out)
check = trimesh.load_mesh(out)
assert check.is_volume and np.allclose(check.extents, (156, 84, 9.6))
print(f'{out.name}   {check.extents} mm   {check.volume/1000:.1f} cm³   {len(check.faces)} triangles')
