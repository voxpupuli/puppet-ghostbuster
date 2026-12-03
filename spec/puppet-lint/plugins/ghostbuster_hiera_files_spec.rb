# frozen_string_literal: true

require 'spec_helper'

ENV['HIERA_YAML_PATH'] = './spec/fixtures/hiera.yaml'

describe 'ghostbuster_hiera_files' do
  let(:code) { '' }

  context 'when run through PuppetLint for a YAML file' do
    let(:linter) { PuppetLint.new }
    let(:code) { "---\ntest: true\n" }

    before do
      allow(ENV).to receive(:fetch).and_call_original
      allow(ENV).to receive(:fetch).with('HIERA_YAML_PATH', false).and_return('./spec/fixtures/hiera.yaml')
      allow(PuppetLint.configuration).to receive(:checks).and_return([:ghostbuster_hiera_files])
      linter.path = path
      linter.code = code
      linter.run
    end

    context 'when the certname does not exist' do
      let(:path) { './data/nodes/rwaffen.betadots.example.com.yaml' }

      it 'warns about the unused file' do
        expect(linter.problems).to contain_warning("Hiera File #{path} seems unused")
      end
    end

    context 'when the certname exists' do
      let(:path) { './data/nodes/bar.example.com.yaml' }

      it 'does not report a problem' do
        expect(linter.problems).to be_empty
      end
    end
  end

  context 'with a custom hierarchy' do
    before do
      allow(YAML).to receive(:load_file).and_return('hierarchy' => [{ 'paths' => hierarchy_paths }])
    end

    context 'when multiple placeholders match the same node' do
      let(:hierarchy_paths) { ['nodes/%{::trusted.certname}-%{facts.is_virtual}.yaml'] }
      let(:path) { './data/nodes/virtual.example.com-true.yaml' }

      it 'does not report a problem' do
        expect(problems).to be_empty
      end
    end

    context 'when the fact value does not match the node' do
      let(:hierarchy_paths) { ['nodes/%{::trusted.certname}-%{facts.is_virtual}.yaml'] }
      let(:path) { './data/nodes/virtual.example.com-false.yaml' }

      it 'warns about the unused file' do
        expect(problems).to contain_warning("Hiera File #{path} seems unused")
      end
    end

    context 'with a fixed path' do
      let(:hierarchy_paths) { ['common.yaml'] }
      let(:path) { './data/common.yaml' }

      it 'does not report a problem when active nodes exist' do
        expect(problems).to be_empty
      end

      it 'warns when no active nodes exist' do
        allow(PuppetGhostbuster::PuppetDB.client).to receive(:request).and_return(PuppetDB::Response.new([], 0))
        expect(problems).to contain_warning("Hiera File #{path} seems unused")
      end
    end

    context 'with an unsupported trusted field' do
      let(:hierarchy_paths) { ['nodes/%{trusted.extensions.role}.yaml'] }
      let(:path) { './data/nodes/unknown.yaml' }

      it 'keeps potentially used files' do
        expect(problems).to be_empty
      end
    end

    context 'when supported and unsupported hierarchy entries match' do
      let(:hierarchy_paths) { ['nodes/%{trusted.extensions.role}.yaml', 'nodes/%{trusted.certname}.yaml'] }
      let(:path) { './data/nodes/unknown.yaml' }

      it 'warns when the supported query finds no node' do
        expect(problems).to contain_warning("Hiera File #{path} seems unused")
      end
    end
  end

  context 'with fix disabled' do
    context 'when a certname file is NOT used' do
      let(:path) { './data/nodes/foo.example.com.yaml' }

      it 'detects one problem' do
        expect(problems.size).to eq(1)
      end

      it 'creates a warning' do
        expect(problems).to contain_warning("Hiera File #{path} seems unused")
      end
    end

    context 'when a certname file is used' do
      let(:path) { './data/nodes/bar.example.com.yaml' }

      it 'does not detect any problem' do
        expect(problems.size).to eq(0)
      end
    end

    context 'when an environment file is NOT used' do
      let(:path) { './data/environment/foo.yaml' }

      it 'detects one problem' do
        expect(problems.size).to eq(1)
      end

      it 'creates a warning' do
        expect(problems).to contain_warning("Hiera File #{path} seems unused")
      end
    end

    context 'when an environment file is used' do
      let(:path) { './data/environment/production.yaml' }

      it 'does not detect any problem' do
        expect(problems.size).to eq(0)
      end
    end

    context 'when an fact is NOT used' do
      let(:path) { './data/virtual/false.yaml' }

      it 'detects one problem' do
        expect(problems.size).to eq(1)
      end

      it 'creates a warning' do
        expect(problems).to contain_warning("Hiera File #{path} seems unused")
      end
    end

    context 'when an fact file is used' do
      let(:path) { './data/virtual/true.yaml' }

      it 'does not detect any problem' do
        expect(problems.size).to eq(0)
      end
    end

    context 'when an fact file is used with wrong extension' do
      let(:path) { './data/virtual/true.eyaml' }

      it 'detects one problem' do
        expect(problems.size).to eq(1)
      end

      it 'creates a warning' do
        expect(problems).to contain_warning("Hiera File #{path} seems unused")
      end
    end

    context 'when using a variable in hierarchy' do
      let(:path) { './data/domain/example.com.yaml' }

      it 'does not detect any problem' do
        expect(problems.size).to eq(0)
      end
    end

    context 'when hierarchy datadir is NOT default and NOT used' do
      let(:path) { './private/nodes/privates.example.com.eyaml' }

      it 'detects one problem' do
        expect(problems.size).to eq(1)
      end

      it 'creates a warning' do
        expect(problems).to contain_warning("Hiera File #{path} seems unused")
      end
    end

    context 'when no hiera.yaml exists' do
      let(:path) { './data/nodes/foo.example.com.yaml' }

      it {
        allow(File).to receive(:exist?).and_return(false)
        ENV.delete('HIERA_YAML_PATH')
        expect(problems.size).to eq(0)
      }
    end

    context 'when HIERA_YAML_PATH is set but does not exist' do
      let(:path) { './data/domain/example.com.yaml' }

      it {
        ENV['HIERA_YAML_PATH'] = './spec/fixtures/j.yaml'
        expect { problems }.to raise_error(Errno::ENOENT)
      }
    end
  end
end
