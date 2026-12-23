# @summary TopoLVM lvmd installation
#
# TopoLVM lvmd installation as a systemd service
#
# @param version
#   TopoLVM lvmd version
#
# @param socket_name
#   Unix domain socket endpoint of gRPC
#
# @param install_xfs
#   Whether to install xfsprogs or not (to manage XFS file system)
#
# @param install_extfs
#   Whether to install e2fsprogs or not (to manage ext4 file system)
#
# @param node_label
#   Optional Kubernetes label key (for example `example.com/lvmd`). When set, the
#   host exports a `kubeinstall::node::label` resource that sets this label to
#   `true` on its Node object. The controller collects it (see
#   `kubeinstall::cluster`) and applies it with kubectl, for workers and for
#   itself alike. Lets the TopoLVM node DaemonSet select exactly the nodes that run
#   lvmd (`node.nodeSelector` in the TopoLVM Helm chart) instead of excluding every
#   control-plane node, so a controller that also runs workloads can serve TopoLVM
#   volumes. Requires PuppetDB (exported resources).
#
# @param cluster_name
#   Cluster name, the tag the controller collects node labels by.
#
# @param node_name
#   Name of the Node object to label.
#
# @example
#   include kubeinstall::topolvm::lvmd
#
# @example Label the node for a TopoLVM node DaemonSet that selects by label
#   class { 'kubeinstall::topolvm::lvmd':
#     node_label => 'example.com/lvmd',
#   }
class kubeinstall::topolvm::lvmd (
  String $version = $kubeinstall::lvmd_version,
  Array[Kubeinstall::TopoLVMDeviceClass] $device_classes = [],
  Stdlib::Unixpath $socket_name = '/run/topolvm/lvmd.sock',
  Boolean $install_xfs = true,
  Boolean $install_extfs = true,
  Optional[Pattern[/\A([a-z0-9]([-a-z0-9]*[a-z0-9])?(\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*\/)?[A-Za-z0-9]([-A-Za-z0-9_.]*[A-Za-z0-9])?\z/]] $node_label = undef,
  String $cluster_name = $kubeinstall::cluster_name,
  Stdlib::Fqdn $node_name = $kubeinstall::node_name,
) {
  $archive      = "lvmd-${version}.tar.gz"
  $source       = "https://github.com/topolvm/topolvm/releases/download/v${version}/lvmd-${version}.tar.gz"

  file { ['/opt/sbin', '/etc/topolvm', '/run/topolvm']:
    ensure => directory,
    owner  => 'root',
    group  => 'root',
    mode   => '0755',
  }

  file { "/opt/lvmd-${version}":
    ensure => directory,
    owner  => 'root',
    group  => 'root',
    mode   => '0755',
  }

  archive { $archive:
    path            => "/tmp/${archive}",
    source          => $source,
    extract         => true,
    extract_command => "tar zxf %s -C /opt/lvmd-${version}",
    extract_path    => "/opt/lvmd-${version}",
    cleanup         => true,
    creates         => "/opt/lvmd-${version}/lvmd",
    require         => File["/opt/lvmd-${version}"],
  }

  file { '/opt/sbin/lvmd':
    owner   => 'root',
    group   => 'root',
    mode    => '0755',
    source  => "/opt/lvmd-${version}/lvmd",
    require => Archive[$archive],
    notify  => Systemd::Unit_file['lvmd.service'],
  }

  $device_classes_config = $device_classes.map |$dev_class| {
    {
      'name'         => $dev_class['name'],
      'volume-group' => $dev_class['volumeGroup'],
    } +
    ($dev_class['spareGB'] ? {
        Integer => { 'spare-gb' => $dev_class['spareGB'] },
        default => {},
    }) +
    ($dev_class['isDefault'] ? {
        Boolean => { 'default' => $dev_class['isDefault'] },
        default => {},
    }) +
    ($dev_class['stripe'] ? {
        Integer => { 'stripe' => $dev_class['stripe'] },
        default => {},
    }) +
    ($dev_class['stripeSize'] ? {
        String => { 'stripe-size' => $dev_class['stripeSize'] },
        default => {},
    }) +
    ($dev_class['lvCreateOptions'] ? {
        Array[String, 1] => { 'lvcreate-options' => $dev_class['lvCreateOptions'] },
        default => {},
    }) +
    ($dev_class['type'] ? {
        String => { 'type' => $dev_class['type'] },
        default => {},
    }) +
    ($dev_class['type'] ? {
        'thin' => {
          'thin-pool' => {
            'name'                => $dev_class['thinPool']['name'],
            'overprovision-ratio' => $dev_class['thinPool']['overprovisionRatio'],
          },
        },
        default => {},
    })
  }

  $config = {
    'socket-name'    => $socket_name,
    'device-classes' => $device_classes_config,
  }

  file { '/etc/topolvm/lvmd.yaml':
    ensure  => file,
    content => to_yaml($config),
    mode    => '0644',
    notify  => Systemd::Unit_file['lvmd.service'],
  }

  if $install_xfs {
    package { 'xfsprogs':
      ensure => installed,
      before => Systemd::Unit_file['lvmd.service'],
    }
  }

  if $install_extfs {
    package { 'e2fsprogs':
      ensure => installed,
      before => Systemd::Unit_file['lvmd.service'],
    }
  }

  systemd::unit_file { 'lvmd.service':
    content => file("${module_name}/topolvm/systemd/lvmd.service"),
    enable  => true,
    active  => true,
  }

  # Same title format as the worker node labels of kubeinstall::cluster, so the
  # controller collects it with them.
  if $node_label {
    @@kubeinstall::node::label { "${node_name}/${node_label}":
      key       => $node_label,
      value     => 'true',
      node_name => $node_name,
      tag       => $cluster_name,
    }
  }
}
