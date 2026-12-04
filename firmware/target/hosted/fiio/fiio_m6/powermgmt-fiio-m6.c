/***************************************************************************
 * FiiO M6 power: the kernel fuel gauge already reports a percentage.
 *
 * /sys/class/power_supply/{ac,usb}/online and battery/{status,capacity} were
 * read on a live device. Voltage tables are deliberately absent: with
 * PERCENTAGE_MEASURE alone Rockbox takes the gauge's number as it is, so no
 * M3K voltage curve is applied to a different cell.
 ****************************************************************************/
#include "powermgmt.h"
#include "power.h"

unsigned short battery_level_disksafe = 5;   /* percent */
unsigned short battery_level_shutoff = 2;    /* percent */

/* Only reached if someone adds VOLTAGE_MEASURE; keep the gauge's shape. */
unsigned short percent_to_volt_discharge[11] =
{
    3400, 3550, 3650, 3700, 3750, 3800, 3860, 3930, 4000, 4100, 4200
};

unsigned short percent_to_volt_charge[11] =
{
    3485, 3650, 3750, 3830, 3880, 3930, 3986, 4062, 4158, 4185, 4196
};
