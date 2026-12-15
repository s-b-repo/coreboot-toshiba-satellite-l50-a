DefinitionBlock ("test.aml", "DSDT", 2, "COREv4", "COREBOOT", 0x20141018)
{
	/* Stand-ins for objects the real DSDT gets from coreboot includes */
	Name (LIDS, 1)
	Method (PNOT, 0, NotSerialized) { }
	#include "acpi/platform.asl"
	Scope (\_SB)
	{
		Device (PCI0)
		{
			Name (_HID, EisaId ("PNP0A08"))
			Device (GFX0)
			{
				Name (_ADR, 0x00020000)
				Method (INCB, 0, NotSerialized) { }
				Method (DECB, 0, NotSerialized) { }
			}
			Device (LPCB)
			{
				Name (_ADR, 0x001f0000)
				#include "acpi/ec.asl"
			}
		}
	}
}
