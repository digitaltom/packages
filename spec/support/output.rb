module OutputHelpers
  # What the block writes to $stdout.
  def capture_stdout
    output = StringIO.new
    $stdout = output
    yield
    output.string
  ensure
    $stdout = STDOUT
  end
end

RSpec.configure { it.include OutputHelpers }
