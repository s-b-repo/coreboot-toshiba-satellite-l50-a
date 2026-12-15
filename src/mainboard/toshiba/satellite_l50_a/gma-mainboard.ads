-- SPDX-License-Identifier: GPL-2.0-or-later

with HW.GFX.GMA;
with HW.GFX.GMA.Display_Probing;

use HW.GFX.GMA;
use HW.GFX.GMA.Display_Probing;

private package GMA.Mainboard is

   -- All outputs are wired to the Intel GPU (the NVIDIA GPU has none).
   --   eDP    : internal 1366x768 panel on DDI A
   --   HDMI2  : HDMI connector on DDI C (only DDI C is strapped as present)
   --   Analog : VGA connector, driven by the PCH through FDI (uses DDI E)
   ports : constant Port_List :=
     (eDP,
      HDMI2,
      Analog,
      others => Disabled);

end GMA.Mainboard;
