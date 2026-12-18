# Shared: an adjustable cable column. The figure faces -Y; the column stands at y (negative = in front of him).
# The pulley's carriage sits on the column's face at any height. update(Q) runs the cable from the attachment
# point Q over the pulley, up the column and down to the stack, and lifts the top plates by the cable drawn out.
import math
from exlib import *

class Column:
    def __init__(self, ex, y, pulley_z, height=2.15, x=0.0, face=1, lifted=5):
        self.ex = ex; self.y = y; self.x = x
        self.stack, self.plates = ex.weight_stack((x, y, 0), height=height, yaw=0 if face > 0 else 180)
        fy = y + 0.085 * face
        ex.box('Carriage', (x, fy - 0.02 * face, pulley_z), (0.12, 0.05, 0.16), ex.metal)
        for sx in (-1, 1): ex.box(f'Cheek{sx}', (x + sx * 0.024, fy + 0.035 * face, pulley_z), (0.008, 0.11, 0.1), ex.metal, bevel=0.3)
        self.r = 0.042
        self.P = Vector((x, fy + 0.045 * face, pulley_z))
        ex.pulley('Pulley', self.P, axis=(1, 0, 0), r=self.r)
        self.top = Vector((x, y, height - 0.14)); ex.pulley('PulleyTopC', self.top, axis=(1, 0, 0), r=0.045)
        self.cab = ex.cable(); self.lifted = lifted; self.rest = None; self.face = face

    def update(self, Q):
        Q = Vector(Q); ex = self.ex
        d = (Q - self.P); L = d.length
        if self.rest is None: self.rest = L
        lift = max(0.0, L - self.rest)
        # leave the pulley on the side the cable comes from
        tang = self.P + Vector((0, 0, self.r if Q.z < self.P.z + 0.02 and False else 0))
        back = self.P + Vector((0, -self.r * self.face, 0))
        pts = [Q, self.P + (d.normalized().cross(Vector((1, 0, 0)))).normalized() * self.r * (1 if d.z < 0 else -1) * 0 + d.normalized() * 0.0,
               back, Vector((self.x, self.y - 0.045 * self.face * 0, self.top.z + 0.045)),
               Vector((self.x, self.y, 0.1 + len(self.plates) * 0.034 + lift))]
        pts = [Q, self.P, Vector((self.x, self.P.y - self.r * self.face, self.P.z)), Vector((self.x, self.P.y - self.r * self.face, self.top.z)),
               self.top + Vector((0, 0, 0.045)), Vector((self.x, self.y, 0.1 + len(self.plates) * 0.034 + lift))]
        ex.set_cable(self.cab, pts)
        n = len(self.plates)
        for i, pl in enumerate(self.plates[-self.lifted:]): pl.location.z = lift
        return lift
