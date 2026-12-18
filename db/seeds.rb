# Creates and updates the distributions and repositories from
# config/repositories.yml, and deletes the ones that the file no longer lists.
# Run it again after you change the file: bin/rails db:seed
Repository.sync_from_config!.each { puts "#{it.distro.ljust(12)} #{it.key}" }
