# volume_controller ohne Linux

Das ist `volume_controller` 3.7.1 von https://github.com/kurenai7968/volume_controller
(MIT-Lizenz, siehe LICENSE), nur ohne den Linux-Teil.

Auf dem Raspberry Pi gibt es kein Mixer-Element „Master“. Die Linux-Fassung des
Plugins wirft dann eine C++-Ausnahme, die nicht abgefangen wird, und die App
stürzt beim Start ab. Denn's IPTV braucht die Gerätelautstärke nur auf dem
Smartphone, auf dem Computer steuert der Player selbst die Lautstärke.

Ohne `linux:` in der pubspec.yaml baut Flutter das Plugin für Linux gar nicht mit.
