class ImportRepositoryJob < ApplicationJob
  queue_as :packages_imports
  # The next scheduled sync retries a failed import, so Sidekiq does not.
  sidekiq_options retry: false

  def perform(repository_id)
    repository = Repository.where(id: repository_id).first
    RepositoryImport.new(repository).call if repository
  end
end
