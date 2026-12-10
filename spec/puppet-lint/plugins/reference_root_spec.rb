# frozen_string_literal: true

require 'spec_helper'
require 'tmpdir'
require 'fileutils'

usage_variants = [true, false]

[
  ['facts', 'lib/facter/test.rb', 'Facter.add(:test) {}', 'manifests/init.pp', '$value = $::test'],
  ['facts', 'lib/facter/test.rb', 'Facter.add(:test) {}', 'templates/reference.erb', '<%= @test %>'],
  ['files', 'files/test.txt', 'content', 'manifests/init.pp', "$value = file('foo/test.txt')"],
  ['functions', 'lib/puppet/parser/functions/test.rb', '', 'manifests/init.pp', '$value = test()'],
  ['functions', 'lib/puppet/parser/functions/test.rb', '', 'templates/reference.erb', '<%= scope.function_test([]) %>'],
  ['templates', 'templates/test.erb', 'content', 'manifests/init.pp', "$value = template('foo/test.erb')"],
  ['templates', 'templates/test.epp', 'content', 'manifests/init.pp', "$value = epp('foo/test.epp')"],
  ['templates', 'templates/test.erb', 'content', 'templates/reference.erb', "<%= scope.function_template(['foo/test.erb']) %>"],
].each do |check, target, content, reference, usage|
  describe "ghostbuster_#{check}" do
    let(:directory) { Dir.mktmpdir('ghostbuster [references] ') }
    let(:environment) { File.join(directory, 'environment') }
    let(:elsewhere) { File.join(directory, 'elsewhere') }
    let(:path) { File.join(environment, 'modules/foo', target) }
    let(:code) { content }

    around do |example|
      settings = PuppetLint.configuration.settings.dup
      FileUtils.mkdir_p([File.dirname(path), elsewhere])
      File.write(path, content)
      PuppetLint.configuration.ghostbuster_environment_root = environment
      Dir.chdir(elsewhere) { example.run }
    ensure
      PuppetLint.configuration.settings.replace(settings)
      FileUtils.remove_entry(directory)
    end

    before do
      allow(PuppetGhostbuster::PuppetDB.client).to receive(:request).and_return(PuppetDB::Response.new([], 0))
    end

    usage_variants.each do |used|
      it "#{used ? 'finds' : 'ignores'} #{reference} references to #{target} #{used ? 'inside' : 'outside'} the selected environment" do
        file = File.join(used ? environment : elsewhere, 'modules/foo', reference)
        FileUtils.mkdir_p(File.dirname(file))
        File.write(file, usage)

        expect(problems.size).to eq(used ? 0 : 1)
      end
    end
  end
end
