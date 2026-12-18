module Api
  module V1
    class PackagesController < ActionController::API
      rescue_from Mongoid::Errors::DocumentNotFound do
        render json: { error: "package not found" }, status: :not_found
      end

      # GET /api/v1/packages?q=vim&distro=tumbleweed&arch=x86_64&page=1&per_page=20
      # Without q, all packages that match the filters.
      def index
        search = PackageSearch.new(
          params[:q], distro: params[:distro], arch: params[:arch],
          page: params[:page], per_page: params[:per_page] || PackageSearch::PER_PAGE
        )
        result = search.call
        expires_in 5.minutes, public: true
        render json: {
          query: search.query, total: result.total, page: result.page, per_page: result.per_page,
          packages: result.packages.map { summary_json(it) }
        }
      end

      # GET /api/v1/packages/vim
      def show
        package = Package.find_by(name_key: Package.key_for(params[:name]))
        repositories = Repository.where(:key.in => package.builds.map(&:repo).uniq).index_by(&:key)
        expires_in 5.minutes, public: true
        # The repositories are in the ETag, because a change of their public_url changes the response.
        render json: package_json(package, repositories) if stale?(etag: [ package, repositories.values ], public: true)
      end

      private

      def summary_json(package)
        { name: package.name, summary: package.summary, distros: package.distros, url: api_v1_package_url(package.name) }
      end

      def package_json(package, repositories)
        package.attributes.slice("name", "summary", "description", "license", "url").merge(
          "builds" => package.builds.sort_by { [ it.distro, it.repo, it.arch, -it.build_time.to_i ] }.map do |build|
            {
              name: build.name, distro: build.distro, repo: build.repo, repo_url: repositories[build.repo]&.public_url,
              arch: build.arch, epoch: build.epoch,
              version: build.version_release, tier: build.tier, build_time: build.build_time&.iso8601,
              download_url: build.download_url(repositories[build.repo])
            }
          end
        )
      end
    end
  end
end
