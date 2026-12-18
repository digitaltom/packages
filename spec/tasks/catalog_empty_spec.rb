require "rails_helper"
require "rake"

RSpec.describe "catalog tasks without repositories" do
  before(:all) { Rails.application.load_tasks if Rake::Task.tasks.empty? }

  it "points to db:seed" do
    %w[catalog:sync catalog:status].each do |task|
      expect { Rake::Task[task].execute(Rake::TaskArguments.new([ :key ], [])) }
        .to raise_error(SystemExit).and output(/Run bin\/rails db:seed/).to_stderr.and output("").to_stdout
    end
  end
end
