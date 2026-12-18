# Runs every 10 minutes (config/schedule.yml). Queues one import for each
# repository in the database. bin/rails db:seed adds the repositories from
# config/repositories.yml. An import of an unchanged repository only downloads repomd.xml.
class SyncRepositoriesJob < ApplicationJob
  queue_as :packages_sync

  def perform
    Repository.pluck(:id).each { ImportRepositoryJob.perform_later(it.to_s) }
  end
end
