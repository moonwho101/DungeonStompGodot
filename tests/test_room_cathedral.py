import math
import unittest

from tools import generate_dungeonNewObjects as generator
from tools import room_builder as rb
from tools import room_cathedral as room


class CathedralTests(unittest.TestCase):
    def test_objects_dat_and_generator_tables_match_the_builder(self):
        tris = room.build_room()
        lines, _ = rb.read_lines(rb.OBJECTS_DAT)
        start, end, _ = rb.find_object(lines, room.NAME)
        stored = rb.parse_triangles(lines[start + 1:end])
        self.assertEqual(len(stored), len(tris))
        for (tex, verts), (saved_tex, saved) in zip(tris, stored):
            self.assertEqual(tex, saved_tex)
            for a, b in zip(verts, saved):
                for x, y in zip(a, b):
                    self.assertAlmostEqual(x, y, places=6)
        x0, _, z0, x1, _, z1 = rb.bounds(tris)
        self.assertEqual(generator.BOUNDING_BOXES_FULL[room.NAME],
                         (math.floor(x0), math.floor(z0), math.ceil(x1), math.ceil(z1)))
        self.assertEqual([e['pos'] for e in generator.OBJECTS[room.NAME]], [p for p, _, _ in room.exits()])
        self.assertEqual(generator.FLOOR_SLOTS[room.NAME], room.floor_slots())
        self.assertEqual(generator.TORCH_POSITIONS[room.NAME], room.torch_positions())
        self.assertEqual(generator.ROOM_LIGHTS[room.NAME], room.room_lights())

    def test_floor_slots_clear_of_piers_and_altar(self):
        piers = [(x, sz * room.W, 40.0) for x in room.PIERS[1:-1] for sz in (1, -1)]
        piers += [(x, z, 60.0) for x in (room.CX0, room.CX1) for z in (room.W, -room.W)]
        for x, z in room.floor_slots():
            for px, pz, half in piers:
                self.assertTrue(abs(x - px) > half + 30 or abs(z - pz) > half + 30, (x, z, px, pz))
            self.assertLess(x, room.AX - 30.0 - 30)


if __name__ == '__main__':
    unittest.main()
