#include <cosmic_kit/cosmic_kit_application.h>

#include "flutter/generated_plugin_registrant.h"

int main(int argc, char** argv) {
  CosmicKitWindow window = {};
  window.application_id = APPLICATION_ID;
  window.title = "Typki";
  window.width = 1280;
  window.height = 820;
  window.min_width = 760;
  window.min_height = 480;
  window.data_folder = "typki";
  return cosmic_kit_run(argc, argv, &window, fl_register_plugins);
}
