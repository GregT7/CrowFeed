// Mealworm dispenser test. Funnel, drum, one notch, hand knob.
// Millimetres. Z up. Drum axis is X. Fill position has the notch facing +Z.
// Drop the drum into the lower half, close the upper half, then screw on the funnel and knob.
// Hardware: 4x M3x20 and 2x M3x12 with nuts, 1x M3x10 into the axle.
// Print lower half base-down, upper half split-face down, drum on its side with the notch up,
// funnel mouth-down, and knob flat. Drum needs support underneath; keep the notch clear.
// Upper-half pad and funnel plate ears need support where the ribs and walls do not reach.

part = "assembly";
$fn = 64;
eps = 0.02;
join = 0.4;

drum_d = 80;
drum_len = 52;
notch_len = 35;
notch_w = 32;
notch_depth = 18;
notch_r = 4;
clearance = 0.6;
axial_clear = 0.6;
wall = 3.2;
axle_d = 8;
axle_hole = 8.8;
outlet = [33, 30];
funnel_h = 28;
funnel_angle = 60;
base_h = 4;
pad_h = 5;
flange_w = 14;
flange_h = 8;
screw_d = 3.4;
screw_head_d = 5.5; // M3 socket head
nut_af = 5.8;
nut_h = 2.8;
pin_d = 3.2;
pin_h = 2.2;
driver_gap = 4; // air between funnel mouth and screw head

drum_r = drum_d / 2;
bore_r = drum_r + clearance;
housing_r = bore_r + wall;
housing_len = drum_len + 2 * axial_clear + 2 * wall;
flange_y = housing_r + flange_w / 2 - join;
screw_x = housing_len / 2 - 11;
screw_y = housing_r + flange_w / 2;
pin_x = 0;
pad_z = housing_r;
base_z = -housing_r - base_h;
pad_x = outlet[0] + 32;
funnel_outer_y = outlet[1] + 2 * (funnel_h / tan(funnel_angle)) + 2 * wall;
// Screws sit on Y, outside the funnel mouth and inside the housing flange screws.
funnel_screw_y = funnel_outer_y / 2 + screw_head_d / 2 + driver_gap;
pad_y = 2 * (funnel_screw_y + screw_d / 2 + wall + 2);
plate_x = pad_x - 6;
plate_y = pad_y - 4;
axle_flat_y = 2.6; // D-flat, clear of the 2.6 mm screw hole
axle_fit = 0.45;
shoulder_h = 3.2;
shoulder_gap = 0.5;
rib_t = 3.5;
rib_ys = [20, 28, 35];
nut_slot = 0.4;
flange_outer_y = housing_r + flange_w;

assert(outlet[0] <= notch_len - 2, "outlet is longer than the notch");
assert(outlet[1] <= notch_w - 2, "outlet is wider than the notch");
assert(funnel_screw_y - screw_head_d / 2 > funnel_outer_y / 2, "funnel covers the funnel screws");
assert(pad_y / 2 + clearance < screw_y - screw_d / 2, "pad covers the housing screws");
assert(axle_flat_y > 1.3 + 1, "axle flat cuts into the screw hole");
assert(rib_ys[2] + rib_t / 2 < funnel_screw_y - nut_af / 2, "rib hits a funnel nut trap");
assert(rib_ys[0] - rib_t / 2 > outlet[1] / 2, "rib hits the outlet");
echo(str("bore diameter mm: ", bore_r * 2));
echo(str("housing length mm: ", housing_len));
echo(str("funnel screw y mm: ", funnel_screw_y));
echo(str("pad y mm: ", pad_y));

module rounded_slot(size, r) {
    hull()
        for (x = [-1, 1], y = [-1, 1])
            translate([x * (size[0] / 2 - r), y * (size[1] / 2 - r), 0])
                cylinder(h = size[2], r = r);
}

module drum() {
    knob_end = housing_len / 2 + 1.2 + 11;
    shoulder_outer = -(housing_len / 2 + shoulder_gap + shoulder_h);
    flat_x0 = housing_len / 2 + 0.6;
    difference() {
        union() {
            rotate([0, 90, 0])
                cylinder(h = drum_len, d = drum_d, center = true);
            translate([(shoulder_outer + knob_end) / 2, 0, 0])
                rotate([0, 90, 0])
                    cylinder(h = knob_end - shoulder_outer, d = axle_d, center = true);
            translate([shoulder_outer + shoulder_h / 2, 0, 0])
                rotate([0, 90, 0])
                    cylinder(h = shoulder_h, d = axle_d + 6, center = true);
        }
        translate([0, 0, drum_r - notch_depth])
            rounded_slot([notch_len, notch_w, notch_depth + eps], notch_r);
        // Shallow D-flat on the knob end only. Leaves the screw hole in solid axle.
        translate([(flat_x0 + knob_end + 1) / 2, axle_flat_y + axle_d, 0])
            cube([knob_end + 1 - flat_x0, axle_d * 2, axle_d + 2], center = true);
        translate([knob_end - 5, 0, 0])
            rotate([0, 90, 0])
                cylinder(h = 12, d = 2.6, center = true);
    }
}

module screw_positions() {
    for (x = [-1, 1], y = [-1, 1])
        translate([x * screw_x, y * screw_y, 0])
            children();
}

module pin_positions() {
    for (y = [-1, 1])
        translate([pin_x, y * screw_y, 0])
            children();
}

module housing_shell() {
    difference() {
        rotate([0, 90, 0])
            cylinder(h = housing_len, r = housing_r, center = true);
        rotate([0, 90, 0])
            cylinder(h = drum_len + 2 * axial_clear, r = bore_r, center = true);
        rotate([0, 90, 0])
            cylinder(h = housing_len + 2, d = axle_hole, center = true);
    }
}

module housing_lower() {
    difference() {
        union() {
            intersection() {
                housing_shell();
                translate([0, 0, -housing_r])
                    cube([housing_len + 2, 2 * housing_r + 2, 2 * housing_r], center = true);
            }
            translate([0, 0, base_z + (base_h + join) / 2])
                cube([housing_len + 4, 2 * (housing_r + flange_w) + 2, base_h + join], center = true);
            for (y = [-1, 1])
                translate([0, y * flange_y, base_z / 2])
                    cube([housing_len, flange_w, -base_z], center = true);
            pin_positions()
                translate([0, 0, -join])
                    cylinder(h = pin_h + join, d = pin_d);
        }
        translate([0, 0, -housing_r / 2])
            cube([outlet[0], outlet[1], housing_r + 2 * base_h + 2], center = true);
        screw_positions()
            translate([0, 0, -flange_h - base_h - 1])
                cylinder(h = flange_h + base_h + 1.2, d = screw_d);
        // Nut traps centered on the screws and open on the outer flange faces.
        for (x = [-1, 1], y = [-1, 1])
            translate([
                x * screw_x,
                y * (screw_y - nut_af / 2 - nut_slot + flange_outer_y + 1) / 2,
                -flange_h + nut_h / 2 + 1.4,
            ])
                cube([
                    nut_af,
                    flange_outer_y + 1 - (screw_y - nut_af / 2 - nut_slot),
                    nut_h,
                ], center = true);
    }
}

module housing_upper() {
    difference() {
        union() {
            intersection() {
                housing_shell();
                translate([0, 0, housing_r])
                    cube([housing_len + 2, 2 * housing_r + 2, 2 * housing_r], center = true);
            }
            translate([0, 0, pad_z + (pad_h - join) / 2])
                cube([pad_x, pad_y, pad_h + join], center = true);
            for (y = [-1, 1])
                translate([0, y * flange_y, flange_h / 2])
                    cube([housing_len, flange_w, flange_h], center = true);
            // Ribs stand on the shell and carry the pad, printed split-face down.
            for (side = [-1, 1], rib_y = rib_ys) {
                rib_outer = rib_y + rib_t / 2;
                rib_foot = sqrt(housing_r * housing_r - rib_outer * rib_outer);
                translate([
                    0,
                    side * rib_y,
                    (rib_foot - join + pad_z + join) / 2,
                ])
                    cube([
                        pad_x - 4,
                        rib_t,
                        pad_z + join - (rib_foot - join),
                    ], center = true);
            }
        }
        translate([0, 0, housing_r / 2])
            cube([outlet[0], outlet[1], housing_r + 2 * pad_h + 2], center = true);
        screw_positions()
            translate([0, 0, -1])
                cylinder(h = flange_h + 2, d = screw_d);
        pin_positions()
            translate([0, 0, -eps])
                cylinder(h = pin_h + 0.5, d = pin_d + 0.5);
        translate([-(plate_x + 0.8) / 2, -(plate_y + 0.8) / 2, pad_z + pad_h - join])
            cube([plate_x + 0.8, plate_y + 0.8, join + 0.2]);
        for (y = [-1, 1])
            translate([0, y * funnel_screw_y, pad_z - 1])
                cylinder(h = pad_h + 2, d = screw_d);
        // Nut traps centered on the funnel screws and open on the pad X ends.
        for (s = [-1, 1])
            translate([
                s * (pad_x / 2 + 1 - nut_af / 2 - nut_slot) / 2,
                s * funnel_screw_y,
                pad_z + 2.3,
            ])
                cube([
                    pad_x / 2 + 1 + nut_af / 2 + nut_slot,
                    nut_af,
                    nut_h,
                ], center = true);
    }
}

module funnel() {
    rise = funnel_h;
    inset = rise / tan(funnel_angle);
    top = [outlet[0] + 2 * inset, outlet[1] + 2 * inset];
    neck = [outlet[0] - 0.8, outlet[1] - 0.8];
    plate_z = pad_z + pad_h;
    difference() {
        union() {
            translate([0, 0, plate_z - 3 + join / 2])
                cube([neck[0], neck[1], 6 + join], center = true);
            translate([0, 0, plate_z + 1.5 - join / 2])
                cube([plate_x, plate_y, 3 + join], center = true);
            hull() {
                translate([0, 0, plate_z + 3])
                    cube([outlet[0] + 2 * wall, outlet[1] + 2 * wall, eps], center = true);
                translate([0, 0, plate_z + 3 + rise])
                    cube([top[0] + 2 * wall, top[1] + 2 * wall, eps], center = true);
            }
        }
        translate([0, 0, plate_z - 3])
            cube([neck[0] - 2 * wall, neck[1] - 2 * wall, 14], center = true);
        hull() {
            translate([0, 0, plate_z])
                cube([outlet[0], outlet[1], eps], center = true);
            translate([0, 0, plate_z + 3 + rise + eps])
                cube([top[0], top[1], eps], center = true);
        }
        for (y = [-1, 1])
            translate([0, y * funnel_screw_y, plate_z + 1.5])
                cylinder(h = 8, d = screw_d, center = true);
    }
}

module knob() {
    difference() {
        union() {
            cylinder(h = 10, d = 32);
            translate([12, 0, 5])
                cube([16, 8, 10], center = true);
        }
        translate([0, 0, -eps])
            intersection() {
                cylinder(h = 10 + 2 * eps, d = axle_d + axle_fit);
                translate([-axle_d, -axle_d, -eps])
                    cube([2 * axle_d, axle_d + axle_flat_y + 0.25, 12]);
            }
        translate([0, 0, -eps])
            cylinder(h = 12, d = screw_d);
        translate([0, 0, 6.6])
            cylinder(h = 3.5, d = 6.2);
    }
}

module knob_placed() {
    translate([housing_len / 2 + 1.2, 0, 0])
        rotate([0, 90, 0])
            knob();
}

module assembly() {
    color("BurlyWood") housing_lower();
    color("Tan") housing_upper();
    color("Goldenrod") drum();
    color("Wheat") funnel();
    color("Sienna") knob_placed();
}

module print_drum() {
    translate([0, 0, drum_r])
        drum();
}

module print_upper() {
    housing_upper();
}

module print_lower() {
    translate([0, 0, -base_z])
        housing_lower();
}

module print_funnel() {
    translate([0, 0, pad_z + pad_h + 3 + funnel_h + 0.02])
        rotate([180, 0, 0])
            funnel();
}

if (part == "drum") drum();
else if (part == "housing_lower") housing_lower();
else if (part == "housing_upper") housing_upper();
else if (part == "funnel") funnel();
else if (part == "knob") knob();
else if (part == "print_drum") print_drum();
else if (part == "print_lower") print_lower();
else if (part == "print_upper") print_upper();
else if (part == "print_funnel") print_funnel();
else assembly();
