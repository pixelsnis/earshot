# Earshot

Finds an EQ for Sennheiser HD 6XX by ear, then keeps it on.

- Drag `Earshot.app` to Applications and open it. Rebuild with `./build.sh` (`./build.sh test` also checks the sound math).
- Keys: ← → keep a side, ↓ no difference, space switches sides, delete undoes, esc hides.
- The tuning starts from oratory1990's HD 6XX measurement fitted to the Harman 2018 over-ear target (data via AutoEq, MIT). See `src/EQ.swift`.
- After tuning, open it from the menu bar to edit: the graph shows you, stock and Harman; the middle of each slider is the Harman setting; delete undoes.
- Export writes a standard parametric EQ file and an eqMac preset to `Music/Earshot`.
