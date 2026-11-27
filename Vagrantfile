IMAGE_NAME = "bento/debian-13"

Vagrant.configure("2") do |config|
    config.ssh.insert_key = false

    config.vm.provider "virtualbox" do |v|
        v.name = "daniel_kozak-debian13"
        v.memory = 4096
        v.cpus = 2
    end

    config.vm.define "debian" do |debian|
        debian.vm.box = IMAGE_NAME
        debian.vm.network "forwarded_port", guest: 22, host: 2206, host_ip: "127.0.0.1"
        debian.vm.network "forwarded_port", guest: 80, host: 8080, host_ip: "127.0.0.1"
        debian.vm.hostname = "debian13"

        # Pomocné soubory se nahrají přes SSH (bez sdílené složky /vagrant)
        debian.vm.provision "file", source: "scripts/sposdk-cert-days.sh", destination: "/tmp/sposdk-cert-days.sh"
        debian.vm.provision "file", source: "scripts/configure-hosts.py", destination: "/tmp/configure-hosts.py"
        debian.vm.provision "file", source: "Zabbix/export/sposdk.cz_hosts.yaml", destination: "/tmp/sposdk.cz_hosts.yaml"

        debian.vm.provision "shell", path: "scripts/install.sh"
        debian.vm.provision "shell", path: "scripts/configure.sh"
    end
end
