# tiny_island 的開關服務、測試與清理（SPEC §13「開關服務與清理」）。
# 人和代理都走這裡：開關與清理的步驟寫死在目標裡，不靠每次臨場想指令（不燒 token），
# 也不會漏掉收尾、讓網路、容器、檔案越積越多。
#
#   make            ＝ make help，列出每個目標
#   自動清理（tidy）只收「確定是本專案測試留下、沒人在用」的東西，up／down／test 開頭會順帶跑；
#   人工目標（prune-*、archive-calls、rm-world、clean-legacy-networks、server-reset）
#   不會被任何其他目標順帶觸發，沒加 YES=1 只列出會做什麼。
#
# macOS 內建的 GNU make 3.81：不用 .ONESHELL、$(file) 這些新版才有的功能。

# ---- 可調的名字與路徑 ----
# Docker 的 project／容器／網路名、測試前綴、image 前綴與 label、大腦 port、會長大的檔案路徑
# 都在 tools/names.env：tools/selftest.sh 直接跑（不經 make）也要讀到同一份，所以不寫在這裡
include tools/names.env
# 實際做事的腳本（迴圈與判斷寫在 shell 裡比寫在 recipe 裡好讀）
LIFECYCLE := tools/lifecycle.sh
# make logs／brain-logs 預設印最後幾行（行）
N ?= 200

SHELL := /bin/sh
.DEFAULT_GOAL := help
# 傳給 tools/lifecycle.sh 的開關：DRY=1 只列、YES=1 真的做、FULL=1 連有 tag 的 image、W=世界名字
export DRY YES FULL W

.PHONY: help up down server-reset brain-up brain-down status logs brain-logs \
	test-pure test-brain test test-all guide report \
	tidy prune-worktrees prune-images prune-cache archive-calls rm-world clean-legacy-networks

help: ## 列出每個目標
	@grep -hE '^[a-zA-Z_-]+:.*## ' Makefile | sed 's/:.*## /\t/' | \
		awk -F'\t' '{ printf "  make %-22s %s\n", $$1, $$2 }'
	@echo ""
	@echo "  參數：G=組（逗號分隔） F=案例過濾  OUT=報告路徑 ARGS='其他 playreport 參數'"
	@echo "        DRY=1 只列不刪（tidy）  YES=1 人工目標真的執行  FULL=1  W=世界  N=行數 FOLLOW=1"

# ---------- 服務 ----------

up: ## 開正式伺服器（只能在主資料夾；先 tidy）
	@$(LIFECYCLE) require-main
	@$(LIFECYCLE) tidy
	docker compose up -d

# 用 stop 不用 down：tools/playreport.sh 要讀 docker logs，容器刪了 log 就沒了
down: ## 停正式伺服器（stop，容器與 log 留著；之後 tidy）
	@$(LIFECYCLE) require-main
	docker compose stop
	@$(LIFECYCLE) tidy

server-reset: ## 【人工 YES=1】log 存到 runs/ 後 docker compose down（刪容器與網路，世界不動）
	@$(LIFECYCLE) server-reset

brain-up: ## 開主機上的大腦服務（已在跑會先停掉舊的再開）
	brain/run.sh

brain-down: ## 停大腦服務
	brain/run.sh stop

status: ## 唯讀：本專案的容器、網路、大腦、worktree、會長大的東西多大
	@$(LIFECYCLE) status

logs: ## 正式伺服器的 log 最後 N 行（FOLLOW=1 持續看）
	docker logs --tail $(N) $(if $(FOLLOW),-f) $(PROD_CONTAINER)

brain-logs: ## 大腦服務的 log 最後 N 行（FOLLOW=1 持續看）
	tail -n $(N) $(if $(FOLLOW),-f) brain/server.log

# ---------- 測試（零 token）----------

test-pure: ## 純計算測試（不開引擎，約一秒；F=過濾）
	tools/puretest.sh $(if $(F),'$(F)')

test-brain: ## 大腦服務＋playreport 的測試（假的 claude）
	tools/braintest.sh

# 開頭先 tidy：中斷過的測試留下的容器先收掉
test: tidy ## 引擎測試（不給 G/F＝全部約 22 分鐘；G=組 F=過濾）
	tools/selftest.sh $(if $(G),-g '$(G)') $(if $(F),'$(F)')

test-all: test-pure test-brain test ## 三種測試都跑

guide: tidy ## 跑全部引擎測試並重新產生 GUIDE.md
	tools/selftest.sh --guide

report: ## 一局的報告（OUT=runs/局.md 另存；ARGS='--from … --compare …'）
	tools/playreport.sh $(if $(OUT),--out '$(OUT)') $(ARGS)

# ---------- 清理 ----------

tidy: ## 自動、安全：收掉 worktree 已不在的測試網路與停了的測試容器、git worktree prune（DRY=1 只列）
	@$(LIFECYCLE) tidy

prune-worktrees: ## 【人工 YES=1】刪沒 lock、乾淨、已併入 origin/main 的 worktree 與分支
	@$(LIFECYCLE) prune-worktrees

prune-images: ## 【人工 YES=1】刪本專案的 dangling image（FULL=1 連 tiny-island-* 有 tag 的）
	@$(LIFECYCLE) prune-images

prune-cache: ## 【人工 YES=1】docker builder prune（全機共用，別的專案重 build 會變慢）
	@$(LIFECYCLE) prune-cache

archive-calls: ## 【人工 YES=1】大腦停著時把 brain/calls.jsonl 搬到 runs/ 並 gzip，留空檔
	@$(LIFECYCLE) archive-calls

rm-world: ## 【人工 YES=1】伺服器停著時刪 server/data/<W>（不能是 .env 現用的世界）
	@$(LIFECYCLE) rm-world

clean-legacy-networks: ## 【人工 YES=1】一次性：刪舊測試留下、0 容器的網路（base_default 等）
	@$(LIFECYCLE) clean-legacy-networks
