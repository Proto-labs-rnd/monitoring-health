#!/usr/bin/env python3
"""
Ollama Health Monitor - Auto restart and fallback system
Monitors Ollama service and switches to fallback if unavailable
"""

import requests
import subprocess
import time
import json
import os
import sys
from datetime import datetime
from typing import Dict, Optional

class OllamaHealthMonitor:
    """Monitor and manage Ollama service health"""
    
    def __init__(self, 
                 ollama_url: str = "http://localhost:11434",
                 remote_url: str = "http://100.120.123.110:11434",
                 max_retries: int = 3,
                 retry_interval: int = 5,
                 fallback_timeout: int = 60,
                 check_interval: int = 10):
        
        self.ollama_url = ollama_url
        self.remote_url = remote_url
        self.max_retries = max_retries
        self.retry_interval = retry_interval
        self.fallback_timeout = fallback_timeout
        self.check_interval = check_interval
        
        # State tracking
        self.last_healthy = None
        self.fallback_active = False
        self.connection_failures = 0
        self.start_time = datetime.now()
        
        # Log file
        self.log_file = "/tmp/ollama-health-monitor.log"
        
    def log(self, message: str, level: str = "INFO"):
        """Log message with timestamp"""
        timestamp = datetime.now().isoformat()
        log_entry = f"[{timestamp}] [{level}] {message}"
        
        print(log_entry)
        
        # Write to log file
        try:
            with open(self.log_file, "a") as f:
                f.write(log_entry + "\n")
        except Exception as e:
            print(f"Failed to write to log file: {e}")
    
    def check_ollama_health(self, url: str) -> Dict[str, any]:
        """Check if Ollama is healthy at given URL"""
        try:
            response = requests.get(f"{url}/api/tags", timeout=5)
            
            if response.status_code == 200:
                models = response.json().get("models", [])
                return {
                    "healthy": True,
                    "models": models,
                    "model_count": len(models),
                    "url": url,
                    "latency": response.elapsed.total_seconds()
                }
            else:
                return {
                    "healthy": False,
                    "error": f"HTTP {response.status_code}",
                    "url": url
                }
                
        except requests.exceptions.ConnectionError:
            return {
                "healthy": False,
                "error": "Connection refused",
                "url": url
            }
        except Exception as e:
            return {
                "healthy": False,
                "error": str(e),
                "url": url
            }
    
    def check_local_ollama(self) -> Dict[str, any]:
        """Check local Ollama service"""
        return self.check_ollama_health(self.ollama_url)
    
    def check_remote_ollama(self) -> Dict[str, any]:
        """Check remote Ollama service"""
        return self.check_ollama_health(self.remote_url)
    
    def start_ollama_service(self) -> bool:
        """Start Ollama service if not running"""
        try:
            # Check if Ollama is already running
            if self.check_local_ollama()["healthy"]:
                self.log("Ollama already running locally")
                return True
            
            self.log("Starting Ollama service...")
            
            # Start Ollama service
            result = subprocess.run(["ollama", "serve"], 
                                 capture_output=True, 
                                 timeout=30,
                                 text=True)
            
            if result.returncode == 0:
                self.log("Ollama service started successfully")
                return True
            else:
                self.log(f"Failed to start Ollama: {result.stderr}")
                return False
                
        except subprocess.TimeoutExpired:
            self.log("Ollama start timeout - service may still be starting")
            return False
        except Exception as e:
            self.log(f"Error starting Ollama: {e}")
            return False
    
    def switch_to_fallback(self) -> bool:
        """Switch to fallback mode"""
        self.fallback_active = True
        self.connection_failures = 0
        self.last_healthy = None
        
        self.log("🚨 SWITCHING TO FALLBACK MODE - Ollama unavailable")
        
        # Create fallback notification
        try:
            # Send ntfy notification
            requests.post("https://ntfy.sh/ollama-alert",
                        data="Ollama monitoring switched to FALLBACK mode",
                        headers={
                            "Content-Type": "text/plain",
                            "Priority": "high",
                            "Title": "Ollama Health Alert"
                        })
        except Exception as e:
            self.log(f"Failed to send fallback notification: {e}")
        
        return True
    
    def switch_to_ollama(self, health_info: Dict[str, any]) -> bool:
        """Switch back to Ollama mode"""
        self.fallback_active = False
        self.connection_failures = 0
        self.last_healthy = datetime.now()
        
        self.log(f"✅ SWITCHING TO OLLAMA MODE - {health_info['url']} healthy ({health_info['model_count']} models)")
        
        # Create success notification
        try:
            requests.post("https://ntfy.sh/ollama-alert",
                        data=f"Ollama restored - Back to normal mode",
                        headers={
                            "Content-Type": "text/plain",
                            "Priority": "normal",
                            "Title": "Ollama Health Restored"
                        })
        except Exception as e:
            self.log(f"Failed to send restoration notification: {e}")
        
        return True
    
    def run_health_check(self) -> Dict[str, any]:
        """Run a single health check cycle"""
        check_start = datetime.now()
        
        # Check local Ollama first (preferred)
        local_health = self.check_local_ollama()
        
        if local_health["healthy"]:
            # Local Ollama is healthy - use it
            if self.fallback_active:
                self.switch_to_ollama(local_health)
            
            self.connection_failures = 0
            self.last_healthy = check_start
            
            return {
                "mode": "ollama_local",
                "healthy": True,
                "health": local_health,
                "duration": (datetime.now() - check_start).total_seconds()
            }
        
        # Local Ollama failed - check remote
        remote_health = self.check_remote_ollama()
        
        if remote_health["healthy"]:
            # Remote Ollama is healthy
            if self.fallback_active:
                self.switch_to_ollama(remote_health)
            
            self.connection_failures = 0
            self.last_healthy = check_start
            
            return {
                "mode": "ollama_remote", 
                "healthy": True,
                "health": remote_health,
                "duration": (datetime.now() - check_start).total_seconds()
            }
        
        # Both Ollama instances failed
        self.connection_failures += 1
        
        # Switch to fallback if we exceed timeout and not already in fallback
        if (not self.fallback_active and 
            self.connection_failures * self.check_interval >= self.fallback_timeout):
            
            self.switch_to_fallback()
        
        return {
            "mode": "fallback" if self.fallback_active else "ollama_failed",
            "healthy": False,
            "local_health": local_health,
            "remote_health": remote_health,
            "connection_failures": self.connection_failures,
            "duration": (datetime.now() - check_start).total_seconds()
        }
    
    def run_monitoring_loop(self, duration_minutes: int = 60):
        """Run continuous monitoring loop"""
        end_time = datetime.now() + timedelta(minutes=duration_minutes)
        check_count = 0
        
        self.log(f"🚀 Starting Ollama Health Monitor for {duration_minutes} minutes")
        self.log(f"Local URL: {self.ollama_url}")
        self.log(f"Remote URL: {self.remote_url}")
        self.log(f"Fallback timeout: {self.fallback_timeout}s")
        
        try:
            while datetime.now() < end_time:
                check_start = datetime.now()
                
                # Run health check
                result = self.run_health_check()
                check_count += 1
                
                # Log result
                if result["healthy"]:
                    self.log(f"✅ {result['mode']} - {result['health']['model_count']} models - {result['duration']:.2f}s")
                else:
                    mode = result['mode']
                    if mode == "fallback":
                        self.log(f"🚨 FALLBACK MODE - Local: {result['local_health']['error']} - Remote: {result['remote_health']['error']}")
                    else:
                        self.log(f"❌ {mode} - Local: {result['local_health']['error']} - Remote: {result['remote_health']['error']} (failures: {result['connection_failures']})")
                
                # Check if we need to try starting Ollama
                if not result["healthy"] and not self.fallback_active:
                    self.log("🔄 Attempting to start local Ollama service...")
                    if self.start_ollama_service():
                        self.log("✅ Ollama service started, will retry in next cycle")
                
                # Wait for next check
                check_duration = (datetime.now() - check_start).total_seconds()
                sleep_time = max(0, self.check_interval - check_duration)
                time.sleep(sleep_time)
        
        except KeyboardInterrupt:
            self.log("Monitoring stopped by user")
        
        except Exception as e:
            self.log(f"Monitoring error: {e}")
        
        finally:
            # Generate summary
            self.log(f"📊 Monitoring Summary:")
            self.log(f"   Total checks: {check_count}")
            self.log(f"   Duration: {datetime.now() - self.start_time}")
            
            if self.last_healthy:
                uptime = datetime.now() - self.last_healthy
                self.log(f"   Last healthy: {uptime.seconds}s ago")
            else:
                self.log(f"   Never healthy")
            
            self.log(f"   Current mode: {self.fallback_active and 'fallback' or 'ollama'}")
            self.log(f"   Connection failures: {self.connection_failures}")

def main():
    """Main function"""
    import argparse
    
    parser = argparse.ArgumentParser(description="Ollama Health Monitor")
    parser.add_argument("--duration", type=int, default=60, help="Monitoring duration in minutes")
    parser.add_argument("--local-url", default="http://localhost:11434", help="Local Ollama URL")
    parser.add_argument("--remote-url", default="http://100.120.123.110:11434", help="Remote Ollama URL")
    parser.add_argument("--timeout", type=int, default=60, help="Fallback timeout in seconds")
    parser.add_argument("--interval", type=int, default=10, help="Check interval in seconds")
    
    args = parser.parse_args()
    
    monitor = OllamaHealthMonitor(
        ollama_url=args.local_url,
        remote_url=args.remote_url,
        fallback_timeout=args.timeout,
        check_interval=args.interval
    )
    
    monitor.run_monitoring_loop(duration_minutes=args.duration)

if __name__ == "__main__":
    # Add datetime import for timedelta
    from datetime import timedelta
    main()