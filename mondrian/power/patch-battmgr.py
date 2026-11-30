#!/usr/bin/env python3
"""Enable the vendor property-ID quirk confirmed in MiCode mondrian-s-oss."""
import pathlib, sys
path=pathlib.Path(sys.argv[1])
text=path.read_text()
old='battmgr->bat_prop_constant_current = of_machine_is_compatible("xiaomi,diting");'
new='battmgr->bat_prop_constant_current = of_machine_is_compatible("xiaomi,diting") ||\n\t\t\t\t\t     of_machine_is_compatible("xiaomi,mondrian");'
if old in text:
    text=text.replace(old,new,1).replace('/* Xiaomi 12T Pro ADSP firmware (BSP enum with BATT_CONSTANT_CURRENT) */','/* Xiaomi SM8475 BSP enum: Diting and Mondrian include BATT_CONSTANT_CURRENT. */')
    path.write_text(text)
elif new not in text:
    raise SystemExit('Unexpected qcom_battmgr source; inspect property-ID handling')
