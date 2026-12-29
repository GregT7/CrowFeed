"""When things happen in the start animation, end animation and roll count.

All times are in seconds. The display draws from these and
src/machine/generate_assets.py builds the sounds from them, so both stay in step.
After a change, rebuild the sounds: python src/machine/generate_assets.py --timed
"""

FOOD_GAP_S = 1.1  # between one food (and its note) and the next
FOOD_POP_S = 0.8  # for a food to grow in or shrink away
FOOD_NOTE_S = 1.0  # how long each food's note rings
SHUTTER_S = 2.8  # for the shutters to open or close

START_OPEN_S = 4.8  # shutters begin to open
START_CHORD_S = START_OPEN_S + SHUTTER_S - 0.1
START_S = 9.5

END_CLOSE_S = 0.4  # shutters begin to close
END_THUD_S = END_CLOSE_S + SHUTTER_S
END_FOODS_S = 4.2  # first food leaves
END_DIM_S = END_FOODS_S + 4 * FOOD_GAP_S
END_DIM_FOR_S = 2.2
END_S = 11.0

# Rolls left are counted as one coin each, up to this many. Past it, only a number.
MAX_ROLL_COINS = 20
COUNT_STEP_S = 1.0  # between coins in the roll count
COUNT_SOUND_S = 0.85  # how long each coin rings
COUNT_HOLD_S = 2.0  # the full count stays up before the button unlocks
