---
name: illustrate-mechanism
description: >-
  Draws an illustrative animation of how a CrowFeed mechanism, assembly, or
  flow works. Use when the user asks for a visual, animation, picture, or
  diagram of how something works, or names this skill.
---

# Illustrate mechanism

Text alone is hard to follow. Draw the thing itself and show the motion.

## When

Run only when the user asks for a visual, animation, picture, diagram, or names this skill.

## Draw

1. Read the source of truth first: CAD, code, or the part the user named. Do not invent geometry, fasteners, or motion.
2. Read and follow the visualize skill. Use inline HTML. For a mechanism, follow `references/diagrams.md`: cross-section or cutaway, not process boxes.
3. Default to an animation of the moving parts. One play control is allowed. First paint must already show the assembled pose.
4. Show one main point. Label parts with short names. Number steps on the drawing if order matters.
5. Keep explanation in the chat, not inside the figure. One to three sentences.

## CrowFeed cues

- Drum axis is X. Fill pose has the notch facing +Z.
- The drum hangs on its axle in the housing. It does not ride on the shell walls.
- The funnel plate screws to the upper housing pad, not to the drum.
- Mealworms fall from the funnel, through the housing hole, into the notch.

## Check

- Motion matches the real assembly order and clearances.
- A still frame still answers the question.
- Labels stay readable at a narrow chat width.
