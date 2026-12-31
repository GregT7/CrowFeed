// CrowFeed enclosure. Millimetres. Z up. Front of the machine is -Y.
// Origin is the centre of the footprint, on the bottom face.
// Set `part` to one of: assembly, body, lid, top, hopper, pocket, tray.
// Hopper size is unknown, so every hopper dimension below is a variable.

part = "assembly";
$fn = 48;
eps = 0.01;

wall = 3;
clearance = 0.6; // per side, for bought parts
m3 = 3.4;
insert_d = 4.2; // M3 heat-set insert hole
insert_h = 6;

// Bought and measured parts.
display = [164.85, 15.24, 102.11];
screen = [111, 63]; // 5 inch 1024x600 active area, approximate
pi = [65, 30, 12]; // Zero 2 W plus a soldered header
camera = [25, 12.4, 24]; // Camera Module 3 Wide
button_head = 60;
button_flange = 71;
button_hole = 56;
button_depth = 64;
battery = [170.18, 66.04, 66.04];
mic = [22.1, 18.0, 7.1];
speaker = [78.7, 16.0, 30.5];
amp = [19.4, 17.8, 7.1];
hub = [76.2, 50.8, 25.4];
breadboard = [84, 55, 8.5]; // 8 mm board plus a little wire room
servo = [32.5, 12.0, 29.85]; // LFD-01M envelope including tabs

// Hopper and metering pocket. Change these once the food and servo travel are measured.
hopper_count = 4;
hopper_inner = [36, 36, 55]; // width, depth, height of the food store
hopper_wall = 2.4;
hopper_gap = 6;
pocket = [22, 18, 14]; // pocket that holds one serving
pocket_wall = 2;
servo_travel = 28; // how far the pocket slides to dump

tray_depth = 28;
tray_lip = 12;
front_margin = 8;

hopper_outer = [
    hopper_inner[0] + 2 * hopper_wall,
    hopper_inner[1] + 2 * hopper_wall,
    hopper_inner[2] + hopper_wall,
];
hopper_row_w = hopper_count * hopper_outer[0] + (hopper_count - 1) * hopper_gap;

inner_w = max(display[0], battery[0], hopper_row_w, button_flange) + 2 * front_margin;
// Button depth and the hopper-plus-battery stack share the same depth.
inner_d = max(button_depth, hopper_outer[1] + battery[1]) + 16;
inner_h = battery[2] + display[2] + tray_lip + 24;
outer = [inner_w + 2 * wall, inner_d + 2 * wall, inner_h + wall];
front_y = -outer[1] / 2;

echo(str("outer mm: ", outer));
echo(str("hopper outer mm: ", hopper_outer));
assert(hopper_inner[0] > pocket[0] + 4, "hopper must be wider than the pocket");
assert(button_hole < button_flange, "button hole must be smaller than the flange");

module rounded_box(size, r = 4) {
    hull()
        for (x = [-1, 1], y = [-1, 1])
            translate([x * (size[0] / 2 - r), y * (size[1] / 2 - r), 0])
                cylinder(h = size[2], r = r);
}

module body() {
    difference() {
        rounded_box(outer);
        translate([0, 0, wall])
            rounded_box([inner_w, inner_d, inner_h + eps], 2);
        // Open front, closed later by the lid. The tray slot stays below it.
        translate([0, front_y, wall + tray_lip + 6 + (inner_h - tray_lip) / 2])
            cube([inner_w - 10, wall * 4, inner_h - tray_lip - 4], center = true);
        translate([0, front_y, wall + tray_lip / 2])
            cube([hopper_row_w + 4, wall * 4, tray_lip], center = true);
    }
    // Shelf under the battery, open at the back so the bank can slide in.
    translate([0, outer[1] / 2 - battery[1] / 2 - wall - 2, wall])
        difference() {
            cube([battery[0] + 2 * clearance + 4, battery[1] + 2 * clearance + 4, 4], center = true);
            translate([0, 6, 1])
                cube([battery[0] + 2 * clearance, battery[1] + 8, 6], center = true);
        }
}

lid_h = inner_h - tray_lip - 8;
lid_z = wall + tray_lip + 6 + lid_h / 2;

module lid() {
    difference() {
        cube([inner_w - 12, wall, lid_h], center = true);
        // Display window, upper half.
        translate([0, 0, lid_h / 2 - screen[1] / 2 - 14])
            cube([screen[0], wall * 3, screen[1]], center = true);
        // Camera above the display.
        translate([0, 0, lid_h / 2 - 7])
            cube([16, wall * 3, 12], center = true);
        // Button, lower middle.
        translate([0, 0, -lid_h / 2 + button_flange / 2 + 6])
            rotate([90, 0, 0])
                cylinder(h = wall * 3, d = button_hole, center = true);
        // Speaker slots and mic hole, beside the button.
        translate([-button_flange / 2 - 16, 0, -lid_h / 2 + 22])
            for (i = [-2 : 2])
                translate([i * 4, 0, 0])
                    cube([1.6, wall * 3, 16], center = true);
        translate([button_flange / 2 + 14, 0, -lid_h / 2 + 22])
            rotate([90, 0, 0])
                cylinder(h = wall * 3, d = 6, center = true);
        for (x = [-1, 1], z = [-1, 1])
            translate([x * (inner_w / 2 - 16), 0, z * (lid_h / 2 - 8)])
                rotate([90, 0, 0])
                    cylinder(h = wall * 3, d = m3, center = true);
    }
}

module hopper() {
    difference() {
        cube(hopper_outer);
        translate([hopper_wall, hopper_wall, hopper_wall])
            cube([hopper_inner[0], hopper_inner[1], hopper_inner[2] + eps]);
        // Outlet into the pocket.
        translate([
            (hopper_outer[0] - pocket[0]) / 2,
            (hopper_outer[1] - pocket[1]) / 2,
            -eps,
        ])
            cube([pocket[0], pocket[1], hopper_wall + 2 * eps]);
    }
}

module pocket_part() {
    difference() {
        cube([pocket[0] + 2 * pocket_wall, pocket[1] + 2 * pocket_wall + servo_travel, pocket[2] + pocket_wall]);
        translate([pocket_wall, pocket_wall, pocket_wall])
            cube([pocket[0], pocket[1], pocket[2] + eps]);
        // Dump opening at the front of the slide.
        translate([pocket_wall, -eps, pocket_wall])
            cube([pocket[0], pocket_wall + 2 * eps, pocket[2]]);
    }
}

module top() {
    difference() {
        rounded_box([outer[0], outer[1], wall]);
        for (x = [-1, 1], y = [-1, 1])
            translate([x * (outer[0] / 2 - 8), y * (outer[1] / 2 - 8), -eps])
                cylinder(h = wall + 2 * eps, d = m3);
    }
}

module tray() {
    difference() {
        cube([hopper_row_w + 8, tray_depth, tray_lip + wall]);
        translate([wall, wall, wall])
            cube([hopper_row_w + 8 - 2 * wall, tray_depth, tray_lip + eps]);
    }
}

module ghost(size, at) {
    translate(at) color([0.2, 0.6, 0.9, 0.35]) cube(size, center = true);
}

module assembly() {
    color("BurlyWood") body();
    translate([0, front_y - wall / 2, lid_z])
        color("Tan") lid();
    translate([0, 0, outer[2]])
        color("BurlyWood") top();
    translate([-(hopper_row_w + 8) / 2, front_y - tray_depth, wall])
        color("Peru") tray();

    start_x = -hopper_row_w / 2;
    hopper_y = outer[1] / 2 - wall - hopper_outer[1];
    hopper_z = wall + battery[2] + 8;
    for (i = [0 : hopper_count - 1]) {
        x = start_x + i * (hopper_outer[0] + hopper_gap);
        translate([x, hopper_y, hopper_z]) color("Goldenrod") hopper();
        translate([
            x + (hopper_outer[0] - pocket[0] - 2 * pocket_wall) / 2,
            hopper_y - servo_travel,
            hopper_z - pocket[2] - pocket_wall,
        ]) color("Khaki") pocket_part();
    }

    // Fit ghosts, not printed.
    ghost(battery, [0, outer[1] / 2 - battery[1] / 2 - wall - 2, wall + battery[2] / 2 + 4]);
    ghost(display, [0, front_y + display[1] / 2 + wall + 2, lid_z + lid_h / 2 - display[2] / 2 - 8]);
    ghost(breadboard, [-inner_w / 2 + breadboard[0] / 2 + 6, 0, wall + breadboard[2] / 2 + 2]);
    ghost(hub, [inner_w / 2 - hub[0] / 2 - 6, -10, wall + hub[2] / 2 + 2]);
    ghost(pi, [0, 8, wall + battery[2] + 18]);
}

if (part == "body") body();
else if (part == "lid") lid();
else if (part == "top") top();
else if (part == "hopper") hopper();
else if (part == "pocket") pocket_part();
else if (part == "tray") tray();
else assembly();
