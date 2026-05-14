# SMITH-WATERMAN HARDWARE ACCELERATOR FOR LOCAL SEQUENCE ALIGNMENT

## Theory: 
--- 
Sequence alignment is a fundamental concept in bioinformatics used to identify regions of similarity that may indicate functional, 
structural, or evolutionary relationships between biological sequences (like DNA, RNA, or proteins). Unlike global alignment 
algorithms, the **Smith-Waterman algorithm** performs *local* sequence alignment. It is designed to find the most similar 
sub-regions between two strings, making it incredibly precise but computationally expensive.
The algorithm relies on dynamic programming. It builds a scoring matrix $H$ by comparing a query sequence $A$ of 
length $n$ and a reference sequence $B$ of length $m$.   
The score for each cell is calculated using the following recurrence relation: 
  
$$
H(i, j) = \max \begin{cases} 
H(i-1, j-1) + W(r_i, q_i) \\ 
H(i, j-1) - \text{gap} \\ 
H(i-1, j) - \text{gap} 
\end{cases}
$$  

Where:
* $W(a_i, b_j)$ is the substitution score (e.g., $+2$ for a match, $-1$ for a mismatch).
* The gap penalty $-1$.  

Because every cell $H(i,j)$ depends on its top, left, and diagonal neighbors, computing this in software takes $O(n \times m)$ time. 
This hardware accelerator maps this 2D dependency onto a physical **Systolic Array**, calculating entire anti-diagonals 
simultaneously and drastically reducing execution time.

# Example: 
Ref Sequence:   A C G T
Query Sequency: A C A T

## Data Loading:
<img width="466" height="334" alt="Untitled Diagram" src="https://github.com/user-attachments/assets/0cb187ec-8629-4003-a67b-a65b248f10ad" />

Highest Score Yeilding Cell: H(3,3) = 5  
Back tracing path:** (3,3) -> (2,2) -> (1,1) -> (0,0) -> STOP  **

```text
Ref:    A  C  G  T
        |  |  *  |
Query:  A  C  A  T
```

## Hardware Architecture: 
> To learn more about the underlying hardware architecture, visit my [2D Systolic Array repository](https://github.com/Maksuzs2401/2D-Systolic-Array-TPU).  

### 1. Data Types & Widths:
* **`data_width` (2 bits):** Instead of passing raw 8-bit ASCII characters through the array, the DNA bases are mapped to a 2-bit encoding (`A=00, C=01, G=10, T=11`).  
* **`score_width` (8 bits):** The dynamic programming matrix uses 8-bit signed integers for accumulating alignment scores, allowing a maximum local alignment score of +127.  
* **`direction_t` (2 bits):** A custom enumerated type used to pass traceback pointers between elements (`ptr_stp`, `ptr_diag`, `ptr_up`, `ptr_left`).  

### 2. Array Dimensions
* **`N` (16):** Defines the dimensions of the systolic grid ($16 \times 16$). This means the array can process a 16-base query against a 16-base reference sequence natively.
> For longer sequences, the AXI-Stream wrapper can stream data in tiled chunks.  
