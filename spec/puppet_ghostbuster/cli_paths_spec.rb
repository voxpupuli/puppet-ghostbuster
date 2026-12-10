# frozen_string_literal: true

require 'spec_helper'
require 'tmpdir'
require 'fileutils'
require 'pathname'
require 'puppet-ghostbuster/cli'

describe PuppetGhostbuster::CLI do
  let(:directory) { Dir.mktmpdir('ghostbuster paths ') }
  let(:environment) { File.join(directory, 'environment') }
  let(:other_directory) { File.join(directory, 'elsewhere') }

  around do |example|
    settings = PuppetLint.configuration.settings.dup
    previous_hiera_file = ENV.fetch('HIERA_YAML_PATH', nil)
    FileUtils.mkdir_p([environment, other_directory])
    example.run
  ensure
    FileUtils.remove_entry(directory)
    PuppetLint.configuration.settings.replace(settings)
    ENV['HIERA_YAML_PATH'] = previous_hiera_file
  end

  before do
    stub_const('PuppetLint::Checks::YAML_COMPATIBLE_CHECKS', PuppetLint::Checks::YAML_COMPATIBLE_CHECKS) if PuppetLint::Checks.const_defined?(:YAML_COMPATIBLE_CHECKS, false)
  end

  [false, true].each do |failure|
    context "when the linter #{failure ? 'fails' : 'succeeds'}" do
      let(:observed_roots) { [] }
      let(:observed_directories) { [] }

      before do
        FileUtils.mkdir_p(File.join(environment, 'modules/foo/templates'))
        File.write(File.join(environment, 'modules/foo/templates/test.erb'), 'content')
        PuppetLint.configuration.ghostbuster_environment_root = '/previous/environment'
        linter = instance_double(PuppetLint::Bin)
        allow(PuppetLint::Bin).to receive(:new).and_return(linter)
        allow(linter).to receive(:run) do
          observed_roots << PuppetLint.configuration.ghostbuster_environment_root
          observed_directories << Dir.pwd
          raise Errno::EACCES, 'test failure' if failure

          0
        end
      end

      it 'sets the selected root and restores the previous root and working directory' do
        original_directory = Dir.pwd
        expect { expect(described_class.new.run(['--check', 'templates', '--data-dir', environment])).to eq(failure ? 1 : 0) }
          .to output(failure ? /test failure/ : '').to_stderr
        expect([observed_roots, observed_directories]).to eq([[environment], [original_directory]])
        expect([PuppetLint.configuration.ghostbuster_environment_root, Dir.pwd]).to eq(['/previous/environment', original_directory])
      end
    end
  end

  path_variants = [false, true].repeated_permutation(3).to_a

  [
    ['classes', 'modules/foo/manifests/init.pp', 'class foo {}', 'class unused {}', 'Class Unused'],
    ['defines', 'modules/foo/manifests/init.pp', 'define bar::foo() {}', 'define unused() {}', 'Define Unused'],
    ['facts', 'modules/foo/lib/facter/test.rb', 'Facter.add(:bar) {}', 'Facter.add(:unused) {}', 'Fact unused'],
    ['files', 'modules/foo/files/test.yaml', "---\nkey: value\n", "---\nkey: value\n", 'File foo/test.yaml'],
    ['functions', 'modules/foo/lib/puppet/parser/functions/test.rb', '# function', '# function', 'Function test'],
    ['hiera_files', 'data/nodes/bar.example.com.yaml', "---\nkey: value\n", "---\nkey: value\n", 'Hiera File'],
    ['templates', 'modules/foo/templates/test.erb', 'template', 'template', 'Template foo/test.erb'],
    ['templates', 'modules/foo/templates/test.epp', 'template', 'template', 'Template foo/test.epp'],
    ['types', 'modules/foo/lib/puppet/type/test.rb', '# type', '# type', 'Type Test'],
  ].each do |check, path, used_content, unused_content, message|
    path_variants.each do |used, absolute, outside|
      context "when checking #{check} (#{path}), #{used ? 'used' : 'unused'}, #{absolute ? 'absolute' : 'relative'}, #{outside ? 'another directory' : 'environment directory'}" do
        let(:hiera_file) { File.join(environment, 'hiera.yaml') }
        let(:args) do
          data_dir = (check == 'hiera_files') ? File.join(environment, 'data') : environment
          config = hiera_file
          unless absolute
            data_dir = "./#{Pathname.new(data_dir).relative_path_from(Pathname.pwd)}"
            config = "./#{Pathname.new(config).relative_path_from(Pathname.pwd)}"
          end
          arguments = ['--check', check, '--data-dir', data_dir]
          arguments.push('--hiera-file', config) if check == 'hiera_files'
          arguments
        end

        around do |example|
          Dir.chdir(outside ? other_directory : environment) { example.run }
        end

        before do
          file = File.join(environment, path)
          FileUtils.mkdir_p(File.dirname(file))
          File.write(file, used ? used_content : unused_content)

          manifest = File.join(environment, 'modules/foo/manifests/references.pp')
          FileUtils.mkdir_p(File.dirname(manifest))
          File.write(manifest, used ? "$fact = $::bar\n$content = file('foo/test.yaml')\n$content = template('foo/test.erb')\n$content = epp('foo/test.epp')\n$value = test()\n" : '')

          # Keep PuppetDB deterministic while exercising the real check and CLI.
          allow(PuppetGhostbuster::PuppetDB).to receive_messages(resources: used ? ['Bar::Foo', 'Test'] : [], classes: used ? ['Foo'] : [])
          allow(PuppetGhostbuster::PuppetDB.client).to receive(:request).and_return(PuppetDB::Response.new(used ? [{}] : [], used ? 1 : 0))
          File.write(hiera_file, "---\nversion: 5\ndefaults:\n  datadir: data\nhierarchy:\n  - path: nodes/%{trusted.certname}.yaml\n")
          # Other checks must work without a usable Hiera configuration.
          ENV['HIERA_YAML_PATH'] = '/nonexistent/hiera.yaml'
        end

        it 'returns the expected status and warnings and restores the working directory' do
          original_directory = Dir.pwd
          expected_output = used ? '' : /#{Regexp.escape(message)}.* seems unused/
          expect { expect(described_class.new.run(args)).to eq(used ? 0 : 1) }.to output(expected_output).to_stdout
          expect(Dir.pwd).to eq(original_directory)
        end
      end
    end
  end
end
