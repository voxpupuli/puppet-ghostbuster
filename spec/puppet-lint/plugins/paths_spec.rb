# frozen_string_literal: true

require 'spec_helper'
require 'tmpdir'
require 'fileutils'

path_forms = %i[absolute relative dot_relative parent]

[
  ['classes', 'manifests/init.pp', 'class unused {}', 'Class Unused'],
  ['defines', 'manifests/init.pp', 'define unused() {}', 'Define Unused'],
  ['facts', 'lib/facter/unused.rb', 'Facter.add(:unused) {}', 'Fact unused'],
  ['files', 'files/unused.txt', 'content', 'File foo/unused.txt'],
  ['functions', 'lib/puppet/parser/functions/unused.rb', '', 'Function unused'],
  ['templates', 'templates/unused.erb', 'content', 'Template foo/unused.erb'],
  ['types', 'lib/puppet/type/unused.rb', '', 'Type Unused'],
].each do |check, target, content, message|
  path_forms.each do |form|
    describe "ghostbuster_#{check}" do
      let(:directory) { Dir.mktmpdir('ghostbuster [paths] ') }
      let(:environment) { File.join(directory, 'environment') }
      let(:target_path) { "nested/modules/foo/#{target}" }
      let(:code) { content }
      let(:path) do
        case form
        when :absolute then File.join(environment, target_path)
        when :relative then target_path
        when :dot_relative then "./#{target_path}"
        when :parent then "./nested/../#{target_path}"
        end
      end

      around do |example|
        settings = PuppetLint.configuration.settings.dup
        file = File.join(environment, target_path)
        FileUtils.mkdir_p([File.dirname(file), File.join(directory, 'elsewhere')])
        File.write(file, content)
        PuppetLint.configuration.ghostbuster_environment_root = environment
        Dir.chdir(File.join(directory, 'elsewhere')) { example.run }
      ensure
        PuppetLint.configuration.settings.replace(settings)
        FileUtils.remove_entry(directory)
      end

      before do
        allow(PuppetGhostbuster::PuppetDB).to receive_messages(classes: [], resources: [])
        allow(PuppetGhostbuster::PuppetDB.client).to receive(:request).and_return(PuppetDB::Response.new([], 0))
      end

      it "checks #{form} paths against the environment root from another working directory" do
        expect(problems).to contain_warning("#{message} seems unused")
      end
    end
  end
end
