# VM-Health-Check

`vm_health_check.sh` checks Linux CPU, memory, and disk utilization. It reports
the VM as healthy only when all three are below 60%; otherwise, it reports
unhealthy.

Run it with Bash:

```sh
chmod +x vm_health_check.sh
./vm_health_check.sh [filesystem-path] [explain]
./vm_health_check.sh explain [filesystem-path]
```

The optional filesystem path defaults to `/` and selects the filesystem whose
disk utilization is checked. CPU utilization is sampled over one second. Pass
`explain` to include why the VM was classified as healthy or unhealthy.