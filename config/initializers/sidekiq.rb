# Sidekiq and sidekiq-cron read REDIS_URL.
Sidekiq.configure_server do |config|
  # Other apps can share this Redis. The "packages_" names keep this process
  # away from their queues, and their processes away from these queues.
  config.queues = %w[packages_sync]

  # All imports download from the same host. This limits the parallel downloads
  # and the memory that imports use.
  config.capsule("imports") do |capsule|
    capsule.concurrency = 2
    capsule.queues = %w[packages_imports]
  end
end
