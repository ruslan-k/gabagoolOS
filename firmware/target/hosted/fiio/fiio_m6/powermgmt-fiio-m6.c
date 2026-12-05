/***************************************************************************
 * FiiO M6 power: the kernel fuel gauge reports the percentage, the cell
 * voltage, and the charging state.
 *
 * With both measures on, Rockbox keeps the gauge's number as the level
 * (voltage_to_battery_level only runs if the gauge fails) and uses the
 * voltage for the two safety thresholds below, so they are millivolts.
 * No M3K curve is applied to this cell: the gauge is the source.
 ****************************************************************************/
#include "powermgmt.h"
#include "power.h"

/* Millivolts, as with every other hosted target once VOLTAGE_MEASURE is on;
 * percent there would read as 5 mV and 2 mV and disable both guards. These
 * are Rockbox's own hosted defaults - not an M6 calibration, which only a
 * controlled discharge can give. */
unsigned short battery_level_disksafe = 3470;
unsigned short battery_level_shutoff = 3400;

/* Only reached if the gauge fails to answer; keep the gauge's shape. */
unsigned short percent_to_volt_discharge[11] =
{
    3400, 3550, 3650, 3700, 3750, 3800, 3860, 3930, 4000, 4100, 4200
};

unsigned short percent_to_volt_charge[11] =
{
    3485, 3650, 3750, 3830, 3880, 3930, 3986, 4062, 4158, 4185, 4196
};
