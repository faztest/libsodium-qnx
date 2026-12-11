import subprocess, select, time, sys, os
LOG = "/home/hatch/workspace/qnx-hackathon/sodium-qemu-test.log"
DISK = "/home/hatch/workspace/qnx-hackathon/qemu-image-sodium/output/disk-qemu"
IFS = "/home/hatch/workspace/qnx-hackathon/qemu-image/output/ifs.bin"
cmd = ["qemu-system-x86_64","-smp","2","--cpu","max","-m","768",
       "-drive",f"file={DISK},format=raw,if=ide,id=drv0",
       "-netdev","user,id=net0","-device","virtio-net-pci,netdev=net0",
       "-object","rng-random,filename=/dev/urandom,id=rng0","-device","virtio-rng-pci,rng=rng0",
       "-kernel",IFS,"-nographic","-serial","mon:stdio"]
print("QEMU Command:", " ".join(cmd), flush=True)
t0=time.time()
p = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
buf=b""; log=open(LOG,"wb")
def pump(seconds):
    global buf
    end=time.time()+seconds
    while time.time()<end:
        r,_,_=select.select([p.stdout],[],[],0.5)
        if r:
            chunk=os.read(p.stdout.fileno(),4096)
            if not chunk: break
            buf+=chunk; log.write(chunk); log.flush()
            sys.stdout.write(chunk.decode(errors="replace")); sys.stdout.flush()
        if p.poll() is not None: break
def wait_for(pat, timeout):
    end=time.time()+timeout
    while time.time()<end:
        if pat.encode() in buf: return True
        pump(1)
        if p.poll() is not None: break
    return pat.encode() in buf
def send(s):
    p.stdin.write(s.encode()); p.stdin.flush()
ok = wait_for("Startup complete", 240)
print(f"\n[driver] startup complete={ok} after {time.time()-t0:.1f}s", flush=True)
pump(5)
if ok:
    send("uname -a\n"); pump(5)
    send("ls /data/sodium-test | wc -l\n"); pump(5)
    send("sh /data/sodium-test/run-tests.sh\n")
    done = wait_for("SODIUM-TESTS-DONE", 2700)
    print(f"\n[driver] tests done={done} after {time.time()-t0:.1f}s", flush=True)
    pump(3)
    send("shutdown -b\n"); pump(20)
if p.poll() is None:
    p.terminate()
    try: p.wait(timeout=10)
    except Exception: p.kill()
print(f"[driver] qemu exit={p.poll()} total {time.time()-t0:.1f}s", flush=True)
log.close()
