# config/schedule.yml runs it without a distribution every 30 minutes, and with
# each distribution in SLOW_DISTROS every 6 hours. Queues one import for each
# repository of the distribution, or of all other distributions. bin/rails db:seed
# adds the repositories from config/repositories.yml. An import of an unchanged
# repository only downloads repomd.xml.
class SyncRepositoriesJob < ApplicationJob
  # Distributions that config/schedule.yml syncs on their own schedule.
  SLOW_DISTROS = %w[tumbleweed].freeze

  queue_as :packages_sync

  def perform(distro = nil)
    repositories = distro ? Repository.where(distro:) : Repository.where(:distro.nin => SLOW_DISTROS)
    repositories.pluck(:id).each { ImportRepositoryJob.perform_later(it.to_s) }
  end
end
