# Alertes healthchecks de srv-1 (2h et 4h15)

- [x] Diagnostic (2026-12-22) : à 2h, reader-hub-poll part avant que BookOrbit écoute (relance après restic) ; à 4h12, reboot de nixos-upgrade (noyau 6.18.67 → 6.18.69).
- [x] Correctif relu (« fusionnable » sur 4d118bf) et fusionné : https://github.com/Crocmagnon/nixos-config/pull/111, commit 76f4cc0 (2026-12-22)
- [ ] Déploiement : `mise run srv-1` depuis main, refusé par le mode auto le 2026-12-22 ; sinon nixos-upgrade l'applique le 2026-12-23 à 04:23
- [ ] Vérifier la première sauvegarde de 02:00 après le déploiement : aucun échec de reader-hub-poll

**Next step** : déployer si Gabriel l'approuve, puis vérifier la nuit suivante.
**Decisions** : pas de correctif demandé pour 4h15 (explication seulement).
**Blocked** : déploiement manuel, attend l'accord de Gabriel.

## En cours
Rien.

## Pour l'utilisateur, non lu
- Déployer maintenant ? Sans cela, le correctif arrive après la sauvegarde du 23/12 à 2h, qui alertera encore. Le déploiement redémarre BookOrbit (10 à 35 s de coupure). Recommandé : oui.
- Délai de grâce de la sonde `reader-hub` (UI healthchecks) : 10 min conseillées, car environ 6 min sans succès lors d'un reboot.
