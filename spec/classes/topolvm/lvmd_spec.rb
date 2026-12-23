# frozen_string_literal: true

require 'spec_helper'

describe 'kubeinstall::topolvm::lvmd' do
  let(:pre_condition) { 'include kubeinstall' }

  on_supported_os.each do |os, os_facts|
    context "on #{os}" do
      let(:facts) { os_facts }

      it { is_expected.to compile.with_all_deps }

      it {
        is_expected.to contain_file('/etc/topolvm/lvmd.yaml')
          .with_content(%r{^\s*socket-name: "/run/topolvm/lvmd.sock"$})
          .with_content(%r{^\s*device-classes: \[\]$})
      }

      it 'exports no node label by default' do
        expect(exported_resources).not_to contain_kubeinstall__node__label(%r{.*})
      end

      context 'with node_label' do
        let(:params) { { node_label: 'example.com/lvmd' } }

        it { is_expected.to compile.with_all_deps }

        it 'exports the label for the controller to set' do
          expect(exported_resources).to contain_kubeinstall__node__label("#{os_facts[:networking]['fqdn']}/example.com/lvmd")
            .with(
              key: 'example.com/lvmd',
              value: 'true',
              node_name: os_facts[:networking]['fqdn'],
              tag: 'kubernetes',
            )
        end
      end

      context 'with an invalid node_label' do
        let(:params) { { node_label: 'not a label' } }

        it { is_expected.to compile.and_raise_error(%r{'node_label' expects}) }
      end

      context 'when config specified with device classes' do
        let(:params) do
          {
            device_classes: [
              {
                'name'        => 'ssd',
                'volumeGroup' => 'myvg1',
                'isDefault'   => true,
                'spareGB'     => 10,
              },
              {
                'name'        => 'ssd-thin',
                'volumeGroup' => 'myvg1',
                'type'        => 'thin',
                'thinPool'    => {
                  'name' => 'thinpool',
                  'overprovisionRatio' => 10.0,
                },
              },
            ]
          }
        end

        it {
          is_expected.to contain_file('/etc/topolvm/lvmd.yaml')
            .with_content(%r{^\s*socket-name: "/run/topolvm/lvmd.sock"$})
            .with_content(%r{volume-group: myvg1})
            .with_content(%r{default: true})
            .with_content(%r{spare-gb: 10})
            .with_content(%r{overprovision-ratio: 10.0})
        }
      end
    end
  end
end
