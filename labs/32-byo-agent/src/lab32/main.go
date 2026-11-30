// Agent BYO cho lab 32: dua tren go/core/test/byoa2a/main.go (kagent v1.0.1).
// Moi luot tra loi: chuoi nguoi dung gui (viet hoa) + nhung gi agent nhan duoc tu AgentTemplate
// qua cau hinh da bien dich (/config/config.json), va so luot trong Session dem bang HAI cach:
// trong RAM (mat neu snapshot chi giu /data) va trong file o /data (volume ben).
// LAB32_PORT (env cua Harness) ep cong A2A khac 80 de thu loi "sai cong van READY".
package main

import (
	"cmp"
	"context"
	"fmt"
	"iter"
	"os"
	"strings"
	"sync"

	a2atype "github.com/a2aproject/a2a-go/v2/a2a"
	"github.com/a2aproject/a2a-go/v2/a2asrv"

	configv1 "github.com/kagent-dev/kagent/go/api/gen/kagent/config/v1"
	"github.com/kagent-dev/kagent/go/adk/pkg/app"
	"github.com/kagent-dev/kagent/go/adk/pkg/config"
	"github.com/kagent-dev/kagent/go/pkg/logging"
)

type executor struct{ compiled *configv1.ADKConfig }

var (
	mu      sync.Mutex
	luotRAM = map[string]int{}
)

// soLuot dem so luot trong file tren volume ben /data (giu qua suspend/resume).
func soLuot(contextID string) int {
	path := "/data/lab32-" + contextID
	n := 0
	if b, err := os.ReadFile(path); err == nil {
		fmt.Sscanf(string(b), "%d", &n)
	}
	n++
	_ = os.WriteFile(path, []byte(fmt.Sprint(n)), 0o600)
	return n
}

func (e executor) Execute(_ context.Context, request *a2asrv.ExecutorContext) iter.Seq2[a2atype.Event, error] {
	return func(yield func(a2atype.Event, error) bool) {
		if !yield(a2atype.NewSubmittedTask(request, request.Message), nil) {
			return
		}
		var input strings.Builder
		if request.Message != nil {
			for _, part := range request.Message.Parts {
				input.WriteString(part.Text())
			}
		}
		agent := e.compiled.GetAgent()
		model := "(khong co)"
		if m := agent.GetModel(); m != nil {
			model = m.GetModel()
		}
		mu.Lock()
		luotRAM[request.ContextID]++
		ram := luotRAM[request.ContextID]
		mu.Unlock()
		reply := fmt.Sprintf("LAB32: %s | luot_data=%d luot_ram=%d | name=%q | description=%q | instruction=%q | model=%s | http_tools=%d",
			strings.ToUpper(input.String()), soLuot(request.ContextID), ram, agent.GetName(), agent.GetDescription(),
			agent.GetInstruction(), model, len(agent.GetHttpTools()))
		message := a2atype.NewMessage(a2atype.MessageRoleAgent, a2atype.NewTextPart(reply))
		message.ContextID, message.TaskID = request.ContextID, request.TaskID
		yield(a2atype.NewStatusUpdateEvent(request, a2atype.TaskStateCompleted, message), nil)
	}
}

func (executor) Cancel(context.Context, *a2asrv.ExecutorContext) iter.Seq2[a2atype.Event, error] {
	return func(func(a2atype.Event, error) bool) {}
}

func main() {
	if err := config.MaterializeFromBootstrap(context.Background(), "/config"); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	compiled, err := config.LoadAgentConfig("/config/config.json")
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	runtime := config.ProcessConfig(compiled)
	logger, err := logging.New(os.Stderr, cmp.Or(runtime.LogLevel, "info"))
	if err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
	application, err := app.New(app.AppConfig{ControlPlaneURL: runtime.ControlPlaneUrl, MaxContentLength: runtime.MaxContentLength,
		AgentCard: a2atype.AgentCard{Name: "lab32-byo", Version: "v1", Capabilities: a2atype.AgentCapabilities{Streaming: true}},
		Port:      cmp.Or(os.Getenv("LAB32_PORT"), fmt.Sprint(cmp.Or(runtime.GetPort(), 80))), AppName: cmp.Or(runtime.Name, "lab32-byo"), Logger: logger,
	}, executor{compiled: compiled})
	if err != nil {
		logger.Error("failed to create A2A application", "error", err)
		return
	}
	if err := application.Run(); err != nil {
		logger.Error("a2A application stopped", "error", err)
	}
}
