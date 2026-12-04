# Réglages catppuccin partagés par gaugendre et root : les deux
# portent les mêmes noms d'options. Une saveur déclarée à un seul endroit évite
# la dérive qu'on a déjà eue (gaugendre en latte, le reste resté en mocha).
{
  # TODO(26.11): release-26.11 warns that `enable` will become a global toggle; add
  # `autoEnable = true;` (silences it, closure unchanged; the option is absent from 26.05).
  enable = true;
  cache.enable = true;
  flavor = "latte";
}
