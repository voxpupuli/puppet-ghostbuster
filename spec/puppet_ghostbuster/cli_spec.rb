# frozen_string_literal: true

require 'spec_helper'
require 'tmpdir'
require 'fileutils'
require 'open3'
require 'puppet-ghostbuster/cli'

RSpec::Matchers.define_negated_matcher :a_string_excluding, :a_string_including

describe PuppetGhostbuster::CLI do
  let(:cli) { described_class.new }
  let(:directory) { Dir.mktmpdir('ghostbuster [cli] ') }
  let(:hiera_file) { File.join(directory, 'hiera.yaml') }
  let(:data_dir) { File.join(directory, 'data') }
  let(:args) { ['--check', 'hiera_files', '--hiera-file', hiera_file, '--data-dir', data_dir] }

  before do
    stub_const('PuppetLint::Checks::YAML_COMPATIBLE_CHECKS', PuppetLint::Checks::YAML_COMPATIBLE_CHECKS) if PuppetLint::Checks.const_defined?(:YAML_COMPATIBLE_CHECKS, false)
  end

  around do |example|
    settings = PuppetLint.configuration.settings.dup
    previous_hiera_file = ENV.fetch('HIERA_YAML_PATH', nil)
    FileUtils.mkdir_p(File.join(data_dir, 'nodes'))
    FileUtils.cp('spec/fixtures/hiera.yaml', hiera_file)
    example.run
  ensure
    FileUtils.remove_entry(directory)
    PuppetLint.configuration.settings.replace(settings)
    ENV['HIERA_YAML_PATH'] = previous_hiera_file
  end

  it 'runs the executable and shows help without requiring paths' do
    output, error, status = Open3.capture3('bundle', 'exec', 'ghostbuster', '--help')
    expect(status.exitstatus).to eq(0)
    expect(output).to include('--check', 'hiera_files', '--hiera-file', '--data-dir', '--exclude')
    expect(error).to be_empty
  end

  ['nodes/unknown.yaml', '.hidden/unknown.yml', 'nodes/unknown.eyaml'].each do |path|
    it "reports the unused file #{path}" do
      FileUtils.mkdir_p(File.dirname(File.join(data_dir, path)))
      File.write(File.join(data_dir, path), "---\nkey: value\n")
      expect { expect(cli.run(args)).to eq(1) }.to output(/Hiera File .*#{Regexp.escape(path)} seems unused/).to_stdout
    end
  end

  it 'ignores non-Hiera files and gives --hiera-file precedence over the environment' do
    File.write(File.join(data_dir, 'common.yaml'), "---\nkey: value\n")
    File.write(File.join(data_dir, 'ignored.txt'), 'not Hiera data')
    ENV['HIERA_YAML_PATH'] = '/nonexistent/hiera.yaml'
    expect { expect(cli.run(args)).to eq(0) }.not_to output.to_stdout
  end

  context 'with exclusions' do
    before do
      File.write(File.join(data_dir, 'common.yaml'), "---\nkey: value\n")
    end

    {
      'archive' => ['archive/unused.yaml', 'nested/archive/unused.yaml', '.hidden/archive/unused.yaml'],
      '^nodes/test-.*\.yaml$' => ['nodes/test-one.yaml', 'nodes/test-two.yaml'],
      'nested/archive' => ['nested/archive/unused.yaml', 'nested/archive/deep/unused.yaml'],
      '\.yml$' => ['unused.yml', '.hidden/unused.yml'],
      'archive|scratch' => ['archive/unused.yaml', 'scratch/unused.yaml', 'nested/scratch/unused.yaml'],
    }.each do |pattern, paths|
      it "excludes targets matching #{pattern}" do
        paths.each do |path|
          FileUtils.mkdir_p(File.dirname(File.join(data_dir, path)))
          File.write(File.join(data_dir, path), "---\nkey: value\n")
        end
        expect { expect(cli.run([*args, '--exclude', pattern])).to eq(0) }.not_to output.to_stdout
      end
    end

    it 'matches substrings in relative paths' do
      File.write(File.join(data_dir, 'archive_other.yaml'), "---\nkey: value\n")
      expect { expect(cli.run([*args, '--exclude', 'archive'])).to eq(0) }.not_to output.to_stdout
    end

    it 'supports directory boundaries to keep similar names' do
      File.write(File.join(data_dir, 'archive_other.yaml'), "---\nkey: value\n")
      expect { expect(cli.run([*args, '--exclude', '(^|/)archive/'])).to eq(1) }
        .to output(/archive_other.yaml seems unused/).to_stdout
    end

    it 'reports when all targets have been excluded' do
      expect { expect(cli.run([*args, '--exclude', '\.yaml$'])).to eq(1) }
        .to output(/No files for hiera_files/).to_stderr
    end

    it 'requires a pattern after --exclude' do
      expect { expect(cli.run([*args, '--exclude'])).to eq(1) }.to output(/missing argument: --exclude/).to_stderr
    end

    it 'rejects invalid regular expressions' do
      expect { expect(cli.run([*args, '--exclude', '['])).to eq(1) }.to output(/ghostbuster:/).to_stderr
    end
  end

  it 'returns success for a file used by an active node' do
    File.write(File.join(data_dir, 'nodes/bar.example.com.yaml'), "---\nkey: value\n")
    expect { expect(cli.run(args)).to eq(0) }.not_to output.to_stdout
  end

  it 'uses HIERA_YAML_PATH when --hiera-file is omitted' do
    ENV['HIERA_YAML_PATH'] = hiera_file
    File.write(File.join(data_dir, 'common.yaml'), "---\nkey: value\n")
    expect { expect(cli.run(['--check', 'hiera_files', '--data-dir', data_dir])).to eq(0) }.not_to output.to_stdout
  end

  it 'finds hiera.yaml in the working directory and accepts relative paths' do
    ENV.delete('HIERA_YAML_PATH')
    File.write(File.join(data_dir, 'unused.yml'), "---\nkey: value\n")
    Dir.chdir(directory) do
      expect { expect(cli.run(['--check', 'hiera_files', '--data-dir', 'data'])).to eq(1) }.to output(/seems unused/).to_stdout
    end
  end

  it 'rejects missing required options and unexpected arguments' do
    [[], ['--check', 'hiera_files'], [*args, 'extra'], [*args, '--unknown']].each do |arguments|
      expect { expect(cli.run(arguments)).to eq(1) }.to output(/ghostbuster:/).to_stderr
    end
  end

  it 'rejects a missing directory' do
    expect { expect(cli.run([*args[0...-1], '/nonexistent/data'])).to eq(1) }
      .to output(/Not a directory/).to_stderr
  end

  it 'rejects an empty data directory' do
    expect { expect(cli.run(args)).to eq(1) }.to output(/No files for hiera_files/).to_stderr
  end

  it 'rejects a missing Hiera configuration' do
    File.unlink(hiera_file)
    expect { expect(cli.run(args)).to eq(1) }.to output(/ghostbuster:.*hiera.yaml/).to_stderr
  end

  it 'leaves YAML parsing and format handling to the Hiera check' do
    File.write(hiera_file, "---\ncustom_backend: example\n")
    allow(PuppetLint::Bin).to receive(:new).and_return(instance_double(PuppetLint::Bin, run: 0))
    allow(YAML).to receive(:load_file).and_call_original
    expect(cli.run([*args[0...-1], directory])).to eq(0)
    expect(YAML).not_to have_received(:load_file)
  end

  it 'rejects a directory supplied as the Hiera configuration' do
    File.unlink(hiera_file)
    FileUtils.mkdir_p(hiera_file)
    expect { expect(cli.run(args)).to eq(1) }
      .to output(/Not a readable Hiera configuration file/).to_stderr
  end

  it 'rejects an unreadable Hiera configuration' do
    allow(File).to receive(:readable?).with(hiera_file).and_return(false)
    expect { expect(cli.run(args)).to eq(1) }
      .to output(/Not a readable Hiera configuration file/).to_stderr
  end

  it 'rejects an unknown check and the old switch' do
    [['--check', 'unknown'], ['--hiera_files']].each do |arguments|
      expect { expect(cli.run(arguments)).to eq(1) }.to output(/ghostbuster:/).to_stderr
    end
  end

  context 'with other Ghostbuster checks' do
    before do
      ENV['HIERA_YAML_PATH'] = '/nonexistent/hiera.yaml'
      allow(PuppetGhostbuster::PuppetDB).to receive_messages(classes: [], resources: [])
      allow(PuppetGhostbuster::PuppetDB.client).to receive(:request).and_return(PuppetDB::Response.new([], 0))
    end

    {
      'classes' => ['manifests/init.pp', "class unused {}\n", 'Class Unused'],
      'defines' => ['manifests/init.pp', "define unused() {}\n", 'Define Unused'],
      'facts' => ['lib/facter/unused.rb', "Facter.add(:unused) {}\n", 'Fact unused'],
      'files' => ['files/unused.yaml', "---\nkey: value\n", 'File test/unused.yaml'],
      'functions' => ['lib/puppet/parser/functions/unused.rb', "# unused function\n", 'Function unused'],
      'templates' => ['templates/unused.erb', "unused template\n", 'Template test/unused.erb'],
      'types' => ['lib/puppet/type/unused.rb', "# unused type\n", 'Type Unused'],
    }.each do |check, (path, content, message)|
      it "runs #{check} without a Hiera configuration" do
        file = File.join(directory, 'modules/test', path)
        FileUtils.mkdir_p(File.dirname(file))
        File.write(file, content)
        expect { expect(cli.run(['--check', check, '--data-dir', directory])).to eq(1) }
          .to output(/#{Regexp.escape(message)} seems unused/).to_stdout
      end
    end

    it 'searches for template references relative to the selected environment' do
      FileUtils.mkdir_p([File.join(directory, 'modules/test/templates'), File.join(directory, 'modules/test/manifests')])
      File.write(File.join(directory, 'modules/test/templates/used.erb'), "used template\n")
      File.write(File.join(directory, 'modules/test/manifests/init.pp'), "$content = template('test/used.erb')\n")
      expect { expect(cli.run(['--check', 'templates', '--data-dir', directory])).to eq(0) }.not_to output.to_stdout
    end

    it 'checks nested EPP templates and ignores other extensions' do
      FileUtils.mkdir_p(File.join(directory, 'modules/test/templates/nested'))
      File.write(File.join(directory, 'modules/test/templates/nested/unused.epp'), "unused template\n")
      %w[yaml txt].each { |extension| File.write(File.join(directory, "modules/test/templates/ignored.#{extension}"), "ignored\n") }
      expect { expect(cli.run(['--check', 'templates', '--data-dir', directory])).to eq(1) }
        .to output(a_string_including('Template test/nested/unused.epp seems unused').and(a_string_excluding('ignored.'))).to_stdout
    end
  end
end
